from hashlib import sha256
from http.client import HTTPConnection
import json
from urllib.parse import urlsplit
import unittest

from prepare_profile_update_fixture import build, build_emulator
from profile_sync_loopback import serve, serve_emulator


class ProfileSyncLoopbackTest(unittest.TestCase):
    host = "192.168.42.2"

    def request(self, url, *, suffix="", headers=None, method="GET"):
        parsed = urlsplit(url)
        self.assertEqual(parsed.hostname, "127.0.0.1")
        conn = HTTPConnection(parsed.hostname, parsed.port, timeout=2)
        try:
            conn.request(method, parsed.path + suffix, headers=headers or {})
            response = conn.getresponse()
            return response.status, response.read(), response.headers
        finally:
            conn.close()

    def test_same_url_delivers_two_exact_revisions_even_with_old_etag(self):
        expected = build(self.host)
        with serve(self.host) as (url, state):
            first = self.request(url)
            self.assertEqual(first[:2], (200, expected["before.yaml"]))
            self.assertTrue(state.wait_sent(0))
            state.advance()
            second = self.request(url, headers={"If-None-Match": first[2]["ETag"]})
            self.assertEqual(second[:2], (200, expected["after.yaml"]))
            self.assertTrue(state.wait_sent(1))
            for result in (first, second):
                self.assertEqual(result[2]["ETag"], '"' + sha256(result[1]).hexdigest() + '"')
                self.assertIn("no-store", result[2]["Cache-Control"])
            self.assertNotEqual(first[2]["ETag"], second[2]["ETag"])
            self.assertEqual([r["responses"] for r in state.receipt()["revisions"]], [1, 1])
            self.assertIs(state.receipt()["deviceValidated"], False)

    def test_no_route_to_advance_and_one_way_host_trigger(self):
        with serve(self.host) as (url, state):
            with self.assertRaises(ValueError):
                state.advance()
            self.assertEqual(self.request(url, suffix="?advance=true")[0], 404)
            self.assertEqual(self.request(url, method="POST")[0], 501)
            with self.assertRaises(ValueError):
                state.advance()
            self.assertEqual(self.request(url)[0], 200)
            self.assertTrue(state.wait_sent(0))
            state.advance()
            with self.assertRaises(ValueError):
                state.advance()
            self.assertEqual([r["responses"] for r in state.receipt()["revisions"]], [1, 0])

    def test_emulator_url_and_lab_route_do_not_cross_lanes(self):
        import yaml
        with self.assertRaises(ValueError):
            build("10.0.2.2")
        fixture = build_emulator()
        self.assertEqual(build_emulator(), fixture)
        revisions = json.loads(fixture["profile-update.json"])["revisions"]
        with serve_emulator() as (host_url, emu_url, state):
            host, emu = urlsplit(host_url), urlsplit(emu_url)
            self.assertEqual((host.hostname, emu.hostname), ("127.0.0.1", "10.0.2.2"))
            self.assertEqual((host.port, host.path), (emu.port, emu.path))
            for index, (file, group) in enumerate((
                ("before.yaml", "AEROVE-LAB-READBACK"),
                ("after.yaml", "AEROVE-LAB-READBACK-UPDATED"),
            )):
                status, body, _ = self.request(host_url)
                self.assertEqual((status, body), (200, fixture[file]))
                self.assertEqual(yaml.safe_load(body), {
                    "mode": "rule",
                    "proxy-groups": [{"name": group, "type": "select", "proxies": ["DIRECT", "REJECT"]}],
                    "rules": [f"IP-CIDR,10.0.2.2/32,{group},no-resolve", "MATCH,REJECT"],
                })
                self.assertTrue(state.wait_sent(index))
                self.assertEqual(revisions[index], dict(file=file, expectedProxyGroup=group,
                                                        profileSourceSha256=sha256(body).hexdigest()))
                self.assertEqual(state.receipt()["revisions"][index]["profileSourceSha256"],
                                 revisions[index]["profileSourceSha256"])
                if index == 0:
                    state.advance()

    def test_non_lab_profile_destination_rejected_before_listening(self):
        with self.assertRaises(ValueError):
            with serve("8.8.8.8"):
                self.fail("invalid profile reached listener startup")


if __name__ == "__main__":
    unittest.main()
