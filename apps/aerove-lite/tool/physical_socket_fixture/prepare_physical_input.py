"""Prepare fixed physical diagnostics arguments offline; never calls adb."""
import argparse
import base64
import ipaddress
import json
from pathlib import Path
import re
import uuid

from verify_signed_pair import APP, BASELINE_SIGNER, DRIVER, RUNNER


def identifier(value, digits):
    if not isinstance(value, str) or not re.fullmatch(r"[a-f0-9]{" + str(digits) + "}", value):
        raise ValueError("Invalid checksum or source identity")
    return value


def canonical_uuid(value):
    if not isinstance(value, str) or str(uuid.UUID(value)) != value:
        raise ValueError("Invalid run or boot identity")
    return value


def lab_ipv4(value):
    if not isinstance(value, str):
        raise ValueError("Expected private IPv4")
    ip = ipaddress.IPv4Address(value)
    networks = tuple(ipaddress.IPv4Network(x) for x in ("10.0.0.0/8", "172.16.0.0/12", "192.168.0.0/16"))
    if str(ip) != value or value == "10.0.2.2" or not any(ip in x for x in networks):
        raise ValueError("Expected a real lab private IPv4")
    return value


def prepare(spec, new_uuid=uuid.uuid4):
    expected = {
        "source", "tree", "apkSha256", "apkSignerSha256", "runnerApkSha256", "fixtureApkSha256",
        "fixtureSignerSha256", "profileSourceSha256", "deviceSerial", "bootId", "host", "phone", "port",
    }
    if not isinstance(spec, dict) or set(spec) != expected:
        raise ValueError("Unexpected physical input fields")
    normalized = {k: identifier(spec[k], 40) for k in ("source", "tree")}
    for k in expected.intersection({
        "apkSha256", "apkSignerSha256", "runnerApkSha256", "fixtureApkSha256",
        "fixtureSignerSha256", "profileSourceSha256",
    }):
        normalized[k] = identifier(spec[k], 64)
    if normalized["apkSignerSha256"] == BASELINE_SIGNER or normalized["fixtureSignerSha256"] == BASELINE_SIGNER:
        raise ValueError("Production signing identity is not allowed")
    if len({normalized[x] for x in ("apkSha256", "runnerApkSha256", "fixtureApkSha256")}) != 3:
        raise ValueError("The three APK roles must be distinct")
    serial = spec["deviceSerial"]
    if not isinstance(serial, str) or not re.fullmatch(r"[A-Za-z0-9_-]{3,80}", serial) or serial.startswith("emulator-"):
        raise ValueError("Expected a physical device serial")
    normalized.update(bootId=canonical_uuid(spec["bootId"]), deviceSerial=serial, runnerComponent=RUNNER + "/" + DRIVER)
    normalized.update(host=lab_ipv4(spec["host"]), phone=lab_ipv4(spec["phone"]))
    if normalized["host"] == normalized["phone"] or type(spec["port"]) is not int or not 1 <= spec["port"] <= 65535:
        raise ValueError("Invalid lab endpoint separation or port")
    normalized["port"] = spec["port"]
    identities = [canonical_uuid(str(new_uuid())) for _ in range(4)]
    if len(set(identities)) != 4 or normalized["bootId"] in identities:
        raise ValueError("Run and challenge identities must be fresh and distinct")
    normalized.update(runId=identities[0], nonces=identities[1:])
    payload = base64.urlsafe_b64encode(json.dumps(normalized, sort_keys=True, separators=(",", ":"),
                                                   ensure_ascii=True).encode()).decode().rstrip("=")
    if not 1 <= len(payload) <= 8192:
        raise ValueError("Physical input exceeds Android parser bound")
    return dict(arguments={key: normalized[key] for key in ("source", "tree", "apkSha256")}
                | {"physicalLabOnly": "true", "physicalRunB64": payload},
                expectedApp=APP, runnerComponent=normalized["runnerComponent"],
                deviceValidated=False, releaseAccepted=False)


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("spec", type=Path)
    p.add_argument("private_output", type=Path)
    a = p.parse_args()
    try:
        if not a.spec.is_file() or a.spec.is_symlink() or not 0 < a.spec.stat().st_size <= 8192:
            raise ValueError("Invalid private input file")
        result = prepare(json.loads(a.spec.read_text()))
        with open(a.private_output, "x", encoding="utf-8", opener=_private_opener) as out:
            out.write(json.dumps(result, sort_keys=True) + "\n")
    except (OSError, ValueError):
        p.exit(2, "Physical diagnostic inputs refused. No device was accessed.\n")


def _private_opener(path, flags):
    import os
    return os.open(path, flags, 0o600)


if __name__ == "__main__":
    main()
