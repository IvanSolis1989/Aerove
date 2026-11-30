import json
import unittest
from urllib.request import urlopen
from uuid import uuid4

from profile_sync_loopback import serve_emulator
from profile_sync_host_barrier import OLD, NEW, advance_from_baseline, verify_completed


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
                            networkHandle="1", serviceOwner=1, sessionGeneration=1)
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
                        dict(marker, nextSourceSha256="0" * 64)):
                with self.assertRaises(ValueError):
                    advance_from_baseline(wire(bad), "fixture", state)
            ack = json.loads(advance_from_baseline(raw, "fixture", state))
            self.assertEqual(ack["sourceSha256"], after["profileSourceSha256"])
            with self.assertRaises(ValueError):
                advance_from_baseline(raw, "fixture", state)
            receipt = dict(qaToken="fixture", scenarioPassed=True, profileSyncControllerAndUiPassed=True,
                           profileSyncBaseline=a, profileSyncUpdated=b, vpnSessionPreserved=True)
            with self.assertRaises(ValueError):
                verify_completed(wire(receipt), raw, "fixture", state)
            with urlopen(host, timeout=2) as response:
                self.assertIn(NEW.encode(), response.read())
            self.assertTrue(state.wait_sent(1))
            self.assertTrue(verify_completed(wire(receipt), raw, "fixture", state)["profileSyncVerified"])
            for bad in (dict(receipt, qaToken="other"), dict(receipt, scenarioPassed=False),
                        dict(receipt, profileSyncUpdated=dict(b, sourceId="8")),
                        dict(receipt, profileSyncUpdated=dict(b, visibleGroup=OLD)),
                        dict(receipt, vpnSessionPreserved=False)):
                with self.assertRaises(ValueError):
                    verify_completed(wire(bad), raw, "fixture", state)


if __name__ == "__main__":
    unittest.main()
