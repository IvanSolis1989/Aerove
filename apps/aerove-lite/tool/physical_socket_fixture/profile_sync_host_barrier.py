"""Bind emulator Sync to a private fixture and an exact completed baseline."""
import hashlib
import json
import re

OLD = "AEROVE-LAB-READBACK"
NEW = "AEROVE-LAB-READBACK-UPDATED"


def _require(condition, message):
    if not condition:
        raise ValueError(message)


def _read(raw):
    _require(isinstance(raw, bytes) and 0 < len(raw) <= 256 * 1024,
             "Unbounded emulator receipt")
    row = json.loads(raw)
    _require(isinstance(row, dict), "Invalid emulator receipt")
    return row


def _group(row, expected, absent, source):
    _require(isinstance(row, dict) and row.get("visibleGroup") == expected
             and row.get("absentGroup") == absent and row.get("sourceSha256") == source,
             "Proxy-group or source mismatch")
    _require(all(isinstance(row.get(key), str) and 0 < len(row[key]) <= 1024
                 for key in ("sourceId", "runtimeRevision", "networkHandle"))
             and re.fullmatch(r"[a-f0-9]{64}", str(row.get("compiledSha256")))
             and all(type(row.get(key)) is int and row[key] > 0
                     for key in ("serviceOwner", "sessionGeneration")), "Invalid runtime identity")
    traffic = row.get("routedTraffic")
    _require(isinstance(traffic, dict) and set(traffic) == {
                 "httpStatus", "bodySha256", "rule", "rulePayload", "chains", "coreEpoch", "routeVersion"}
             and type(traffic["httpStatus"]) is int and traffic["httpStatus"] == 200
             and traffic["bodySha256"] == source and traffic["rule"] == "IP-CIDR"
             and traffic["rulePayload"] == "10.0.2.2/32" and traffic["chains"] == ["DIRECT", expected]
             and isinstance(traffic["coreEpoch"], str) and traffic["coreEpoch"] == row.get("coreEpoch")
             and re.fullmatch(r"[1-9][0-9]{0,19}", traffic["coreEpoch"])
             and int(traffic["coreEpoch"]) <= 2**64 - 1
             and isinstance(traffic["routeVersion"], str)
             and re.fullmatch(r"0|[1-9][0-9]{0,19}", traffic["routeVersion"])
             and int(traffic["routeVersion"]) <= 2**64 - 1,
             "Missing successful Rule-routed HTTP evidence through the expected select group")


def _stopped(row, previous):
    _require(isinstance(row, dict) and row.get("previousNetworkHandle") == previous["networkHandle"]
             and type(row.get("ownedVpnCount")) is int and row["ownedVpnCount"] == 0
             and row.get("uiStartVisible") is True
             and type(row.get("elapsedRealtimeMs")) is int and row["elapsedRealtimeMs"] > 0,
             "Missing released VPN and stopped UI evidence")


def advance_from_baseline(raw, token, state):
    row = _read(raw)
    _require(re.fullmatch(r"[a-zA-Z0-9_-]{1,80}", token) and token == row.get("qaToken"),
             "Wrong run token")
    nonce = row.get("nonce")
    _require(isinstance(nonce, str) and re.fullmatch(
        r"[a-f0-9]{8}(?:-[a-f0-9]{4}){3}-[a-f0-9]{12}", nonce), "Wrong host barrier nonce")
    before, after = state.receipt()["revisions"]
    _group(row.get("baseline"), OLD, NEW, before["profileSourceSha256"])
    _require(row.get("nextSourceSha256") == after["profileSourceSha256"], "Wrong next content hash")
    state.advance()
    return (json.dumps(dict(qaToken=token, nonce=nonce,
                            baselineRequestSha256=hashlib.sha256(raw).hexdigest(),
                            sourceSha256=after["profileSourceSha256"]),
                       sort_keys=True) + "\n").encode()


def verify_completed(raw, marker, token, state):
    row, baseline = _read(raw), _read(marker)
    _require(token == row.get("qaToken") == baseline.get("qaToken")
             and row.get("scenarioPassed") is True
             and row.get("profileSyncControllerAndUiPassed") is True,
             "Missing successful device-native and visible UI evidence")
    mode = row.get("outboundModeUi")
    phases = {"rule": 0, "global": 2, "direct": 1}
    _require(isinstance(mode, dict) and type(mode.get("initial")) is str
             and mode["initial"] in phases and mode.get("current") == "rule"
             and type(mode.get("tapCount")) is int and mode["tapCount"] == phases[mode["initial"]],
             "Missing dashboard Rule mode proof")
    old, new = state.receipt()["revisions"]
    _require(old["responses"] >= 1 and new["responses"] >= 1, "Both HTTP revisions must have been served")
    before, after = row.get("profileSyncBaseline"), row.get("profileSyncUpdated")
    _require(before == baseline.get("baseline"), "Baseline is from a different attempt")
    _group(before, OLD, NEW, old["profileSourceSha256"])
    _group(after, NEW, OLD, new["profileSourceSha256"])
    _require(before["sourceId"] == after["sourceId"]
             and all(before[key] != after[key] for key in ("runtimeRevision", "compiledSha256")),
             "No replacement of the selected profile projection")
    session_preserved = all(before[key] == after[key] for key in
                            ("networkHandle", "serviceOwner", "sessionGeneration"))
    _require(row.get("vpnSessionPreserved") is session_preserved, "Incorrect VPN continuity report")
    reconnected = row.get("profileSyncReconnected")
    _group(reconnected, NEW, OLD, new["profileSourceSha256"])
    _require(row.get("profileSyncReconnectPassed") is True
             and all(reconnected[key] == after[key] for key in ("sourceId", "compiledSha256"))
             and reconnected["networkHandle"] != after["networkHandle"],
             "Reconnect did not retain the updated profile on a fresh VPN")
    stopped, final = row.get("profileSyncStopped"), row.get("profileSyncFinalStopped")
    _stopped(stopped, after)
    _stopped(final, reconnected)
    _require(type(reconnected.get("elapsedRealtimeMs")) is int
             and stopped["elapsedRealtimeMs"] < reconnected["elapsedRealtimeMs"] < final["elapsedRealtimeMs"],
             "VPN stop and reconnect evidence is out of order")
    return {"profileSyncVerified": True, "routingTrafficVerified": True, "ruleModeUiVerified": True,
            "vpnSessionPreserved": session_preserved,
            "stopReconnectVerified": True, "finalVpnStopped": True,
            "releaseAccepted": False}


def verify_process_restart(previous_raw, restarted_raw, token):
    previous, restarted = _read(previous_raw), _read(restarted_raw)
    _require(isinstance(token, str) and re.fullmatch(r"sync-[a-f0-9]{32}", token)
             and restarted.get("qaToken") == token and previous.get("qaToken") != token
             and previous.get("stage") == "profile-sync-candidate-stopped"
             and previous.get("scenarioPassed") is True
             and restarted.get("stage") == "profile-sync-process-restart-stopped"
             and restarted.get("scenarioPassed") is True
             and restarted.get("profileSyncProcessRestartPassed") is True,
             "Missing completed Sync and fresh-process scenarios")
    _require(restarted.get("profileSyncPreviousReceiptSha256") == hashlib.sha256(previous_raw).hexdigest()
             and all(key in previous and restarted.get(key) == previous[key]
                     for key in ("source", "tree", "apkSha256", "workflow", "runAttempt", "sdk"))
             and all(type(row.get("pid")) is int and row["pid"] > 0 for row in (previous, restarted))
             and previous["pid"] != restarted["pid"],
             "Fresh process receipt does not match the completed Sync build")

    resumed = previous.get("profileSyncReconnected")
    _require(isinstance(resumed, dict) and isinstance(resumed.get("sourceSha256"), str),
             "Missing verified previous Meow revision")
    active = restarted.get("profileSyncRestarted")
    _group(active, NEW, OLD, resumed["sourceSha256"])
    _require(all(active[key] == resumed.get(key) for key in ("sourceId", "compiledSha256"))
             and active["networkHandle"] != resumed.get("networkHandle"),
             "Fresh VPN did not apply the persisted projection")
    _require(all(isinstance(row.get("processInstance"), str)
                 and re.fullmatch(r"[a-f0-9]{32}", row["processInstance"]) for row in (resumed, active))
             and resumed["processInstance"] != active["processInstance"], "Meow process identity was reused")
    persisted = restarted.get("profileSyncRestartPersisted")
    _require(isinstance(persisted, dict)
             and all(persisted.get(key) == resumed[key] for key in ("sourceId", "sourceSha256"))
             and persisted.get("ruleModeUi") is True and persisted.get("selectedProfileUi") is True,
             "Selected imported profile or Rule mode did not survive process restart")

    final = restarted.get("profileSyncRestartStopped")
    _stopped(final, active)
    prior_stop = previous.get("profileSyncFinalStopped")
    _require(isinstance(prior_stop, dict) and type(prior_stop.get("elapsedRealtimeMs")) is int
             and final["elapsedRealtimeMs"] > prior_stop["elapsedRealtimeMs"],
             "Fresh-process Stop did not occur after the completed Sync")
    return {"processRestartVerified": True}
