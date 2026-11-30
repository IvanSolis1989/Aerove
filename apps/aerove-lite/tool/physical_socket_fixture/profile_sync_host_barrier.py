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
    return {"profileSyncVerified": True, "vpnSessionPreserved": session_preserved,
            "releaseAccepted": False}
