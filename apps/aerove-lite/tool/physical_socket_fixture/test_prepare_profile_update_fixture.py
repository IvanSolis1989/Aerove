import hashlib
import json
from pathlib import Path
from tempfile import TemporaryDirectory
import unittest

import yaml

from prepare_lab_profile import GROUP_NAME, render
from prepare_profile_update_fixture import FILES, UPDATED_GROUP, build, stage


class ProfileUpdateFixtureTest(unittest.TestCase):
    host = "192.168.42.2"

    def test_same_route_contract_and_two_content_bound_group_names(self):
        files = build(self.host)
        self.assertEqual(build(self.host), files)
        self.assertEqual(files["before.yaml"], render(self.host, group_readback=True))
        receipt = json.loads(files["profile-update.json"])
        names = []
        hashes = []
        for spec in receipt["revisions"]:
            data = files[spec["file"]]
            self.assertEqual(hashlib.sha256(data).hexdigest(), spec["profileSourceSha256"])
            hashes.append(spec["profileSourceSha256"])
            profile = yaml.safe_load(data)
            group = profile.pop("proxy-groups")
            self.assertEqual(group, [{
                "name": spec["expectedProxyGroup"], "type": "select", "proxies": ["DIRECT", "REJECT"]
            }])
            names.append(group[0]["name"])
            self.assertEqual(profile, yaml.safe_load(render(self.host)))
        self.assertEqual(names, [GROUP_NAME, UPDATED_GROUP])
        self.assertNotEqual(*hashes)
        self.assertFalse(receipt["deviceValidated"])
        self.assertFalse(receipt["releaseAccepted"])

    def test_existing_target_and_non_lab_host_do_not_overwrite_or_stage(self):
        with TemporaryDirectory() as tmp:
            root = Path(tmp)
            target = root / "test"
            with self.assertRaises(ValueError):
                stage("8.8.8.8", target)
            self.assertFalse(target.exists())
            stage(self.host, target)
            before = {path.name: path.read_bytes() for path in target.iterdir()}
            self.assertEqual(set(before), set(FILES))
            with self.assertRaises(FileExistsError):
                stage("192.168.42.3", target)
            self.assertEqual(before, {path.name: path.read_bytes() for path in target.iterdir()})


if __name__ == "__main__":
    unittest.main()
