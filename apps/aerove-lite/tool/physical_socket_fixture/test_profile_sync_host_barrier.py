import hashlib
import json
import unittest
from urllib.request import urlopen
from uuid import uuid4

from profile_sync_loopback import serve_emulator
from profile_sync_host_barrier import OLD, NEW, advance_from_baseline, verify_completed, verify_process_restart


def wire(value):
    return json.dumps(value).encode()


class ProfileSyncBarrierTest(unittest.TestCase):
    def test_two_revisions_and_negative_evidence(self):
        with serve_emulator() as (host, _, state):
            before, after = state.receipt()["revisions"]
            def group(which, visible, absent, revision):
                return dict(sourceId="7", sourceSha256=which["profileSourceSha256"],
                            runtimeRevision=revision, compiledSha256=revision * 64,
                            visibleGroup=visible, absentGroup=absent,
                            networkHandle="1", serviceOwner=1, sessionGeneration=1, coreEpoch="7",
                            routedTraffic=dict(httpStatus=200, bodySha256=which["profileSourceSha256"],
                                               rule="IP-CIDR", rulePayload="10.0.2.2/32", chains=["DIRECT", visible],
                                               coreEpoch="7", routeVersion="3"))
            a = group(before, OLD, NEW, "a")
            b = group(after, NEW, OLD, "b")
            marker = dict(qaToken="fixture", nonce=str(uuid4()), baseline=a,
                          nextSourceSha256=after["profileSourceSha256"])
            raw = wire(marker)
            with self.assertRaises(ValueError):
                advance_from_baseline(raw, "fixture", state)
            with urlopen(host, timeout=2) as response:
                self.assertIn(OLD.encode(), response.read())
            self.assertTrue(state.wait_sent(0))
            for bad in (dict(marker, qaToken="other"), dict(marker, nonce="bad"),
                        dict(marker, nextSourceSha256="0" * 64),
                        dict(marker, baseline=dict(a, routedTraffic=None)),
                        dict(marker, baseline=dict(a, routedTraffic=dict(a["routedTraffic"], rule=""))),
                        dict(marker, baseline=dict(a, routedTraffic=dict(a["routedTraffic"], chains=["DIRECT"]))),
                        dict(marker, baseline=dict(a, routedTraffic=dict(a["routedTraffic"], chains=["DIRECT", NEW])))):
                with self.assertRaises(ValueError):
                    advance_from_baseline(wire(bad), "fixture", state)
            ack = json.loads(advance_from_baseline(raw, "fixture", state))
            self.assertEqual(ack["sourceSha256"], after["profileSourceSha256"])
            with self.assertRaises(ValueError):
                advance_from_baseline(raw, "fixture", state)
            receipt = dict(qaToken="fixture", scenarioPassed=True, profileSyncControllerAndUiPassed=True,
                           profileSyncBaseline=a, profileSyncUpdated=b, vpnSessionPreserved=True,
                           outboundModeUi=dict(initial="global", current="rule", tapCount=2),
                           profileSyncReconnectPassed=True,
                           profileSyncStopped=dict(previousNetworkHandle="1", ownedVpnCount=0,
                                                   uiStartVisible=True, elapsedRealtimeMs=100),
                           profileSyncReconnected=dict(b, networkHandle="2", sessionGeneration=2,
                                                       elapsedRealtimeMs=200),
                           profileSyncFinalStopped=dict(previousNetworkHandle="2", ownedVpnCount=0,
                                                        uiStartVisible=True, elapsedRealtimeMs=300))
            with self.assertRaises(ValueError):
                verify_completed(wire(receipt), raw, "fixture", state)
            with urlopen(host, timeout=2) as response:
                self.assertIn(NEW.encode(), response.read())
            self.assertTrue(state.wait_sent(1))
            result = verify_completed(wire(receipt), raw, "fixture", state)
            self.assertTrue(result["profileSyncVerified"])
            self.assertTrue(result["routingTrafficVerified"])
            self.assertTrue(result["ruleModeUiVerified"])
            self.assertTrue(result["stopReconnectVerified"])
            self.assertTrue(result["finalVpnStopped"])
            for bad in (dict(receipt, qaToken="other"), dict(receipt, scenarioPassed=False),
                        dict(receipt, profileSyncUpdated=dict(b, sourceId="8")),
                        dict(receipt, profileSyncUpdated=dict(b, visibleGroup=OLD)),
                        dict(receipt, vpnSessionPreserved=False),
                        dict(receipt, outboundModeUi=None),
                        dict(receipt, outboundModeUi=dict(initial="global", current="direct", tapCount=1)),
                        dict(receipt, outboundModeUi=dict(initial="global", current="rule", tapCount=1))):
                with self.assertRaises(ValueError):
                    verify_completed(wire(bad), raw, "fixture", state)
            resumed, stopped, final = (receipt[key] for key in
                                       ("profileSyncReconnected", "profileSyncStopped", "profileSyncFinalStopped"))
            for field, evidence in (
                ("profileSyncReconnected", None),
                ("profileSyncReconnectPassed", False),
                ("profileSyncReconnected", dict(resumed, sourceId="8")),
                ("profileSyncReconnected", dict(resumed, sourceSha256=before["profileSourceSha256"])),
                ("profileSyncReconnected", dict(resumed, visibleGroup=OLD)),
                ("profileSyncReconnected", dict(resumed, compiledSha256="c" * 64)),
                ("profileSyncReconnected", dict(resumed, networkHandle="1")),
                ("profileSyncStopped", None),
                ("profileSyncStopped", dict(stopped, ownedVpnCount=1)),
                ("profileSyncStopped", dict(stopped, uiStartVisible=False)),
                ("profileSyncStopped", dict(stopped, previousNetworkHandle="2")),
                ("profileSyncFinalStopped", None),
                ("profileSyncFinalStopped", dict(final, ownedVpnCount=1)),
                ("profileSyncFinalStopped", dict(final, previousNetworkHandle="1")),
                ("profileSyncFinalStopped", dict(final, elapsedRealtimeMs=199)),
                ("profileSyncReconnected", dict(resumed, elapsedRealtimeMs=100)),
            ):
                with self.subTest(field=field, evidence=evidence), self.assertRaises(ValueError):
                    verify_completed(wire(dict(receipt, **{field: evidence})), raw, "fixture", state)
            for field in ("profileSyncUpdated", "profileSyncReconnected"):
                applied = receipt[field]
                traffic = applied["routedTraffic"]
                for bad in (None, dict(traffic, httpStatus=404), dict(traffic, httpStatus=True),
                            dict(traffic, bodySha256=before["profileSourceSha256"]),
                            dict(traffic, rule=""), dict(traffic, rule="MATCH"),
                            dict(traffic, rulePayload="10.0.2.3/32"), dict(traffic, chains=["REJECT", NEW]),
                            dict(traffic, chains=[]), dict(traffic, chains=["DIRECT"]),
                            dict(traffic, chains=["DIRECT", OLD]), dict(traffic, chains=[NEW, "DIRECT"]),
                            dict(traffic, coreEpoch="8"), dict(traffic, routeVersion="00"),
                            dict(traffic, routeVersion=str(2**64)), dict(traffic, rawBody="private")):
                    with self.subTest(field=field, traffic=bad), self.assertRaises(ValueError):
                        verify_completed(wire(dict(receipt, **{field: dict(applied, routedTraffic=bad)})),
                                         raw, "fixture", state)

    def test_restart_binds_new_process_and_persisted_routed_profile(self):
        source = "a" * 64
        token = "sync-" + "b" * 32
        build = dict(source="c" * 40, tree="d" * 40, apkSha256="e" * 64, workflow="123",
                     runAttempt="1", sdk=35)
        previous = wire(dict(
            build, qaToken="sync-" + "f" * 32, pid=321, stage="profile-sync-candidate-stopped",
            scenarioPassed=True, profileSyncFinalStopped=dict(elapsedRealtimeMs=300),
            profileSyncReconnected=dict(sourceId="7", sourceSha256=source, compiledSha256="b" * 64,
                                        networkHandle="2", processInstance="a" * 32),
        ))
        persisted = dict(sourceId="7", sourceSha256=source, ruleModeUi=True, selectedProfileUi=True)
        native = dict(
            sourceId="7", sourceSha256=source, compiledSha256="b" * 64, runtimeRevision="new",
            networkHandle="3", serviceOwner=1, sessionGeneration=1, visibleGroup=NEW, absentGroup=OLD,
            coreEpoch="1", processInstance="c" * 32,
            routedTraffic=dict(httpStatus=200, bodySha256=source, rule="IP-CIDR",
                               rulePayload="10.0.2.2/32", chains=["DIRECT", NEW], coreEpoch="1", routeVersion="0"),
        )
        stopped = dict(previousNetworkHandle="3", ownedVpnCount=0, uiStartVisible=True, elapsedRealtimeMs=400)
        restarted = dict(
            build, qaToken=token, pid=432, stage="profile-sync-process-restart-stopped",
            scenarioPassed=True, profileSyncProcessRestartPassed=True,
            profileSyncPreviousReceiptSha256=hashlib.sha256(previous).hexdigest(),
            profileSyncRestartPersisted=persisted, profileSyncRestarted=native, profileSyncRestartStopped=stopped,
        )
        self.assertEqual(verify_process_restart(previous, wire(restarted), token), {"processRestartVerified": True})
        for field, value in (
            ("pid", 321), ("runAttempt", "2"), ("profileSyncPreviousReceiptSha256", "0" * 64),
            ("profileSyncRestartPersisted", dict(persisted, selectedProfileUi=False)),
            ("profileSyncRestartPersisted", dict(persisted, ruleModeUi=False)),
            ("profileSyncRestartPersisted", dict(persisted, sourceSha256="0" * 64)),
            ("profileSyncRestarted", dict(native, processInstance="a" * 32)),
            ("profileSyncRestarted", dict(native, networkHandle="2")),
            ("profileSyncRestarted", dict(native, visibleGroup=OLD)),
            ("profileSyncRestarted", dict(native, routedTraffic=None)),
            ("profileSyncRestarted", dict(native, routedTraffic=dict(native["routedTraffic"], chains=["DIRECT"]))),
            ("profileSyncRestarted", dict(native, routedTraffic=dict(native["routedTraffic"], chains=["DIRECT", OLD]))),
            ("profileSyncRestartStopped", dict(stopped, ownedVpnCount=1)),
            ("profileSyncRestartStopped", dict(stopped, elapsedRealtimeMs=299)),
        ):
            with self.subTest(field=field, value=value), self.assertRaises(ValueError):
                verify_process_restart(previous, wire(dict(restarted, **{field: value})), token)


if __name__ == "__main__":
    unittest.main()
