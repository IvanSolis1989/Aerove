"""Emit a credential-free lab profile permitting only one isolated IPv4."""
import argparse
import hashlib
import json
from pathlib import Path

from prepare_physical_input import _private_opener, lab_ipv4


GROUP_NAME = "AEROVE-LAB-READBACK"


def render(host, *, group_readback=False):
    address = lab_ipv4(host)
    # No subscriptions, credentials, DNS servers, controllers or user
    # settings. Android owns the TUN interface and lab UI settings.
    # Exercise the controller readback without changing the existing TCP route.
    groups = (f"proxy-groups:\n  - name: {GROUP_NAME}\n"
              "    type: select\n    proxies: [DIRECT, REJECT]\n"
              if group_readback else "")
    return ("mode: rule\n" + groups +
            "rules:\n"
            f'  - "IP-CIDR,{address}/32,DIRECT,no-resolve"\n'
            '  - "MATCH,REJECT"\n').encode("ascii")


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("lab_host_ipv4")
    p.add_argument("output", type=Path)
    p.add_argument("--group-readback", action="store_true",
                   help="add a synthetic group without changing TCP routing")
    a = p.parse_args()
    try:
        profile = render(a.lab_host_ipv4, group_readback=a.group_readback)
        with open(a.output, "xb", opener=_private_opener) as out:
            out.write(profile)
    except (OSError, ValueError):
        p.exit(2, "Lab profile refused. No device or network was accessed.\n")
    receipt = dict(profileSourceSha256=hashlib.sha256(profile).hexdigest(),
                   deviceValidated=False, releaseAccepted=False)
    if a.group_readback:
        receipt["expectedProxyGroup"] = GROUP_NAME
    print(json.dumps(receipt, sort_keys=True))


if __name__ == "__main__":
    main()
