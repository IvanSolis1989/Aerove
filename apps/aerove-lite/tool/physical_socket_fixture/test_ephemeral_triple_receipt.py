"""Check that architecture evidence describes the verified app, runner and fixture."""
from contextlib import redirect_stdout
from io import StringIO
import json
from pathlib import Path
import struct
import tempfile
import unittest
from unittest.mock import patch
from zipfile import ZipFile

import ephemeral_triple_receipt as receipt


def elf64(machine):
    image = bytearray(120)
    image[:7] = b"\x7fELF\x02\x01\x01"
    struct.pack_into("<HHI", image, 16, 3, machine, 1)
    struct.pack_into("<Q", image, 32, 64)
    struct.pack_into("<HHH", image, 52, 64, 56, 1)
    struct.pack_into("<IIQQQQQQ", image, 64, 1, 5, 0, 0, 0, len(image), len(image), 16384)
    return bytes(image)


def write_apk(path, entries):
    path.parent.mkdir(parents=True, exist_ok=True)
    with ZipFile(path, "w") as apk:
        for name, image in entries.items():
            apk.writestr(name, image)


class TripleArchitectureTest(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        self.app = self.root / "build/app/outputs/apk/release/app-release.apk"
        self.runner = self.root / "build/flutter-host/platform-qa/outputs/apk/release/platform-qa-release.apk"
        self.fixture_dir = self.root / "fixture"
        self.fixture = self.fixture_dir / "fixture.apk"
        write_apk(self.runner, {"classes.dex": b"dex\n035\0runner"})
        write_apk(self.fixture, {"classes.dex": b"dex\n035\0fixture"})

    def app_entries(self, abi, machine):
        return {f"lib/{abi}/{name}": elf64(machine) for name in (
            "libapp.so", "libflutter.so", "libaerove_meow_core.so", "libaerove_filter_helper.so",
            "libaerove_filter_jni.so",
        )}

    def test_triplet_accepts_each_native_abi_and_keeps_arm64_schema(self):
        for abi, machine in (("arm64-v8a", 183), ("x86_64", 62)):
            with self.subTest(abi=abi):
                write_apk(self.app, self.app_entries(abi, machine))
                pair = dict(appSha256=receipt.digest(self.app), runnerSha256=receipt.digest(self.runner),
                            targetMappingSha256="a" * 64, keepRulesSha256="b" * 64, signerSha256="c" * 64,
                            deviceValidated=False, releaseAccepted=False)
                fixture = dict(fixtureApkSha256=receipt.digest(self.fixture), fixtureSignerSha256="d" * 64)
                args = ["ephemeral_triple_receipt.py", "--app-dir", str(self.root), "--graph", "graph",
                        "--tools", "tools", "--analyzer", "analyzer", "--fixture-dir", str(self.fixture_dir)]
                if abi == "x86_64":
                    args.extend(["--abi", abi])
                stdout = StringIO()
                with (patch.object(receipt, "collect", return_value=pair) as assemble,
                      patch.object(receipt, "fixture_contents", return_value=fixture) as sign_fixture,
                      patch("sys.argv", args), redirect_stdout(stdout)):
                    receipt.main()
                    assemble.assert_called_once()
                    sign_fixture.assert_called_once()
                result = json.loads(stdout.getvalue())
                expected = dict(pair, **fixture, packagesVerified=3)
                if abi == "x86_64":
                    expected.update(abi=abi, apkAbi={"app": abi, "runner": "dex-only", "fixture": "dex-only"})
                self.assertEqual(result, expected)

    def test_app_rejects_renamed_foreign_and_mixed_native_binaries(self):
        for abi, machine, foreign_abi, foreign_machine in (
            ("x86_64", 62, "arm64-v8a", 183), ("arm64-v8a", 183, "x86_64", 62),
        ):
            with self.subTest(abi=abi):
                write_apk(self.app, self.app_entries(abi, foreign_machine))
                with self.assertRaisesRegex(ValueError, "ELF machine"):
                    receipt.apk_architecture(self.app, receipt.digest(self.app), abi=abi)
                extra = {f"lib/{foreign_abi}/libextra.so": elf64(foreign_machine)}
                write_apk(self.app, self.app_entries(abi, machine) | extra)
                with self.assertRaisesRegex(ValueError, "foreign or invalid native path"):
                    receipt.apk_architecture(self.app, receipt.digest(self.app), abi=abi)

    def test_architecture_cannot_be_bound_to_another_apk_digest(self):
        write_apk(self.app, self.app_entries("x86_64", 62))
        with self.assertRaisesRegex(ValueError, "verified digest"):
            receipt.apk_architecture(self.app, "0" * 64, abi="x86_64")

    def test_dex_only_roles_reject_native_even_with_matching_abi(self):
        for path, abi, machine in ((self.runner, "x86_64", 62), (self.fixture, "arm64-v8a", 183)):
            with self.subTest(path=path.name):
                write_apk(path, {"classes.dex": b"dex\n035\0", f"lib/{abi}/libexample.so": elf64(machine)})
                with self.assertRaisesRegex(ValueError, "no native libraries"):
                    receipt.apk_architecture(path, receipt.digest(path))
                write_apk(path, {"classes.dex": b"forged header"})
                with self.assertRaisesRegex(ValueError, "invalid DEX"):
                    receipt.apk_architecture(path, receipt.digest(path))


if __name__ == "__main__":
    unittest.main()
