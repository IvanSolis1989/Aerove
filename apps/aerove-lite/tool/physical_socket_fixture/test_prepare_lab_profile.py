import ipaddress
import unittest
import yaml

from prepare_lab_profile import GROUP_NAME, render


class LabProfileTest(unittest.TestCase):
    def test_single_literal_destination(self):
        for address in ("10.14.2.16", "172.31.0.2", "192.168.22.10"):
            with self.subTest(address=address):
                data = render(address)
                self.assertEqual(data, render(address))
                profile = yaml.safe_load(data)
                self.assertEqual(set(profile), {"mode", "rules"})
                self.assertEqual(profile["mode"], "rule")
                rule, fallback = profile["rules"]
                family, cidr, policy, resolution = rule.split(",")
                self.assertEqual((family, policy, resolution), ("IP-CIDR", "DIRECT", "no-resolve"))
                self.assertEqual(list(ipaddress.ip_network(cidr)), [ipaddress.ip_address(address)])
                self.assertEqual(fallback, "MATCH,REJECT")

    def test_readback_group_does_not_change_routing(self):
        address = "192.168.22.10"
        enabled = render(address, group_readback=True)
        self.assertEqual(enabled, render(address, group_readback=True))
        profile = yaml.safe_load(enabled)
        self.assertEqual(profile.pop("proxy-groups"), [
            {"name": GROUP_NAME, "type": "select", "proxies": ["DIRECT", "REJECT"]}
        ])
        self.assertEqual(profile, yaml.safe_load(render(address)))

    def test_external_emulator_and_yaml_injection_refused(self):
        for address in ("8.8.8.8", "10.0.2.2", "localhost", "192.168.2.1/24",
                        "192.168.02.1", "192.168.2.1\nrules: ['MATCH,DIRECT']", "::1"):
            for readback in (False, True):
                with self.subTest(address=address, readback=readback), self.assertRaises(ValueError):
                    render(address, group_readback=readback)


if __name__ == "__main__":
    unittest.main()
