"""Generate offline before/after profiles for the isolated Sync regression."""
import argparse
import hashlib
import json
from pathlib import Path

from prepare_lab_profile import GROUP_NAME, render
from prepare_physical_input import _private_opener

EMULATOR_HOST_ALIAS = "10.0.2.2"
UPDATED_GROUP = "AEROVE-LAB-READBACK-UPDATED"
FILES = ("before.yaml", "after.yaml", "profile-update.json")


def build(host):
    return _from_baseline(render(host, group_readback=True), "physical-lab")


def build_emulator():
    # Isolate the alias exception from the physical profile validator.
    placeholder = "192.168.254.5"
    before = render(placeholder, group_readback=True)
    old_rule = f"IP-CIDR,{placeholder}/32,DIRECT,no-resolve".encode("ascii")
    new_rule = f"IP-CIDR,{EMULATOR_HOST_ALIAS}/32,{GROUP_NAME},no-resolve".encode("ascii")
    if before.count(old_rule) != 1:
        raise ValueError("Expected one exact emulator route substitution")
    return _from_baseline(before.replace(old_rule, new_rule, 1), "emulator-loopback")


def _from_baseline(before, lane):
    anchor = f"  - name: {GROUP_NAME}\n".encode("ascii")
    if before.count(anchor) != 1:
        raise ValueError("Expected exactly one original group definition")
    after = before.replace(anchor, f"  - name: {UPDATED_GROUP}\n".encode("ascii"), 1)
    if lane == "emulator-loopback":
        rule = f"IP-CIDR,{EMULATOR_HOST_ALIAS}/32,{GROUP_NAME},no-resolve".encode("ascii")
        if after.count(rule) != 1:
            raise ValueError("Expected exactly one original emulator group route")
        updated_rule = f"IP-CIDR,{EMULATOR_HOST_ALIAS}/32,{UPDATED_GROUP},no-resolve".encode("ascii")
        after = after.replace(rule, updated_rule, 1)
    profiles = {"before.yaml": (before, GROUP_NAME), "after.yaml": (after, UPDATED_GROUP)}
    receipt = dict(
        kind="isolated-profile-sync-input-v1", lane=lane, deviceValidated=False, releaseAccepted=False,
        revisions=[
            dict(file=name, expectedProxyGroup=group, profileSourceSha256=hashlib.sha256(data).hexdigest())
            for name, (data, group) in profiles.items()
        ],
    )
    if lane == "physical-lab":
        receipt.pop("lane")
    return {name: data for name, (data, _) in profiles.items()} | {
        "profile-update.json": (json.dumps(receipt, sort_keys=True) + "\n").encode("ascii"),
    }


def stage(host, target):
    inputs = build(host)
    target.mkdir(mode=0o700)
    emitted = []
    try:
        # The receipt is last: a partial collection is never a valid fixture.
        for name in FILES:
            path = target / name
            with open(path, "xb", opener=_private_opener) as output:
                emitted.append(path)
                output.write(inputs[name])
    except OSError:
        for path in reversed(emitted):
            path.unlink()
        target.rmdir()
        raise


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("lab_host_ipv4")
    parser.add_argument("new_output_dir", type=Path)
    args = parser.parse_args()
    try:
        stage(args.lab_host_ipv4, args.new_output_dir)
    except (OSError, ValueError):
        parser.exit(2, "Isolated Sync fixture refused; no device or network was accessed.\n")


if __name__ == "__main__":
    main()
