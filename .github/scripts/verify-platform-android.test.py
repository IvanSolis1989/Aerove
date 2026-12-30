"""Exercise split identity, signing policy, and asset verification without a signing key."""

import hashlib
import importlib.util
import json
from pathlib import Path
import struct
import subprocess
import tempfile
import unittest
from unittest.mock import patch
import zipfile


SPEC = importlib.util.spec_from_file_location(
    "verify_android", Path(__file__).with_name("verify-platform-android.py")
)
verify = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(verify)
SOURCE = "a" * 40
CORE = "b" * 40
CERTIFICATE = b"public certificate fixture; no signing key"
SIGNER = hashlib.sha256(CERTIFICATE).hexdigest()


class VerifyAndroidTest(unittest.TestCase):
    def setUp(self):
        work = tempfile.TemporaryDirectory()
        self.addCleanup(work.cleanup)
        self.root = Path(work.name)
        self.output = self.root / "output"
        self.output.mkdir()
        self.certificate = self.root / "signer.der"
        self.certificate.write_bytes(CERTIFICATE)
        self.assets = {
            asset: f"pinned bytes for {asset}".encode()
            for asset in sorted(verify.REQUIRED_PRODUCTION_ASSETS | {"assets/data/additional.asset"})
        }
        self.expected_identity = ("dev.aerove.concord", "2026123006", "0.2.1")
        self.reported_code = None
        self.reported_abi = {}
        self.apk_signer = SIGNER
        for target in verify.TARGETS.values():
            self.write_apk(target)

    def write_apk(self, target, *, changed_asset=None, extra_asset=None):
        abi, native_target, elf_class, machine = target
        elf = b"\x7fELF" + bytes((elf_class, 1)) + bytes(10) + struct.pack("<HH", 3, machine)
        with zipfile.ZipFile(self.root / f"app-{abi}-release.apk", "w") as package:
            for library in verify.REQUIRED_LIBRARIES:
                package.writestr(f"lib/{abi}/{library}", elf)
            package.writestr(
                "assets/flutter_assets/NativeAssetsManifest.json",
                json.dumps({"native-assets": {native_target: verify.NATIVE_ASSETS}}),
            )
            for asset, content in self.assets.items():
                package.writestr(
                    f"assets/flutter_assets/{asset}",
                    b"unexpected bundled data" if asset == changed_asset else content,
                )
            if extra_asset is not None:
                package.writestr(f"assets/flutter_assets/{extra_asset}", b"untracked data fixture")

    def fake_tool_output(self, command, *args):
        if command == "git":
            if args[0] == "ls-tree":
                self.assertEqual(args, ("ls-tree", "-r", "-z", SOURCE, "--", f"{verify.APP}/assets/data/"))
                return "".join(f"100644 blob {'c' * 40}\t{verify.APP}/{asset}\0" for asset in self.assets)
            return "c" * 40
        if command.name == "apksigner":
            return f"Number of signers: 1\nV2 Signer: certificate SHA-256 digest: {self.apk_signer}\n"
        self.assertEqual(command.name, "aapt")
        abi = args[-1].name.removeprefix("app-").removesuffix("-release.apk")
        package, code, version = self.expected_identity
        code = self.reported_code or code
        return (
            f"package: name='{package}' versionCode='{code}' versionName='{version}'\n"
            f"native-code: '{self.reported_abi.get(abi, abi)}'\n"
        )

    def fake_read_source(self, argv, **_kwargs):
        self.assertEqual(argv[:2], ["git", "show"])
        prefix = f"{SOURCE}:{verify.APP}/"
        self.assertTrue(argv[2].startswith(prefix))
        content = self.assets[argv[2].removeprefix(prefix)]
        return subprocess.CompletedProcess(argv, 0, content, b"")

    def verify_bundle(
        self, channel="stable", build_status="0", source_status="0",
        last_distributed="2026122902", minimum_release_version="0.2.1",
    ):
        _, code, version = self.expected_identity
        file_version = version if channel == "stable" else f"{version}.{code}"
        tag = f"concord-v{version}" if channel == "stable" else f"concord-v{version}+{code}"
        args = [
            SOURCE, CORE, str(self.root), str(self.output), version, code, file_version,
            str(self.certificate), str(self.root), "llvm-readelf", build_status, source_status,
            channel, tag, last_distributed, minimum_release_version,
        ]
        with (
            patch.object(verify, "PRODUCTION_SIGNER", SIGNER),
            patch.object(verify, "run_text", side_effect=self.fake_tool_output),
            patch.object(verify.subprocess, "run", side_effect=self.fake_read_source),
            patch.object(verify, "verify_exports"),
        ):
            return verify.main(args)

    def read_json(self, name):
        return json.loads((self.output / name).read_text(encoding="utf-8"))

    def assert_rejected(self, arch, diagnostic):
        self.assertEqual(self.verify_bundle(), 1)
        self.assertEqual({file.name for file in self.output.iterdir()}, {"android-verification.json"})
        target = self.read_json("android-verification.json")["targets"][arch]
        self.assertFalse(target["verified"])
        self.assertIn(diagnostic, target["error"])

    def test_production_checks_and_copies_the_complete_matrix(self):
        self.assertEqual(self.verify_bundle(), 0)
        manifest = self.read_json("manifest.json")
        self.assertEqual(manifest["checksums"], "AEROVE-Concord-0.2.1-SHA256SUMS")
        self.assertEqual({entry["arch"] for entry in manifest["artifacts"]}, set(verify.TARGETS))
        report = self.read_json("android-verification.json")
        self.assertEqual((report["applicationId"], report["versionCode"]), self.expected_identity[:2])
        hashes = {name: hashlib.sha256(content).hexdigest() for name, content in self.assets.items()}
        self.assertEqual(report["bundledAssetSha256"], hashes)
        self.assertEqual(report["appEnv"], "stable")
        for entry in manifest["artifacts"]:
            self.assertEqual((entry["channel"], entry["version"], entry["signerSha256"]), ("stable", "0.2.1", SIGNER))
            self.assertEqual(entry["name"], f"AEROVE-Concord-0.2.1-android-{entry['arch']}.apk")
            self.assertEqual(entry["sha256"], verify.file_sha256(self.output / entry["name"]))
            self.assertEqual(report["targets"][entry["arch"]]["bundledAssetSha256"], hashes)

    def test_production_rejects_the_preview_installation_identity(self):
        self.expected_identity = ("dev.aerove.concord.dev", "2026123006", "0.2.1")
        self.assert_rejected("arm64", "Wrong application ID or version")

    def test_production_rejects_an_unpinned_certificate(self):
        self.apk_signer = "d" * 64
        self.assert_rejected("arm64", "APK signer does not match")

    def test_production_rejects_the_wrong_packaged_build_number(self):
        self.reported_code = "2026123005"
        self.assert_rejected("arm64", "Wrong application ID or version")

    def test_production_rejects_an_incorrect_packaged_geo_file(self):
        self.write_apk(verify.TARGETS["armv7"], changed_asset="assets/data/GEOSITE.dat")
        self.assert_rejected("armv7", "Packaged assets/data/GEOSITE.dat differs")

    def test_production_rejects_untracked_extra_assets(self):
        self.write_apk(verify.TARGETS["amd64"], extra_asset="assets/data/ASN.mmdb")
        self.assert_rejected("amd64", "unexpected=['assets/data/ASN.mmdb']")

    def test_production_rejects_runtime_only_data_even_if_tracked(self):
        self.assets["assets/data/GEOIP.metadb"] = b"runtime-only data fixture"
        self.assert_rejected("arm64", "Runtime-only MMDB must not be bundled")

    def test_production_requires_geosite_in_the_fixed_source(self):
        del self.assets["assets/data/GEOSITE.dat"]
        self.assert_rejected("arm64", "Fixed source is missing Android release assets: assets/data/GEOSITE.dat")

    def test_production_rejects_an_incorrect_split_abi(self):
        self.reported_abi["x86_64"] = "arm64-v8a"
        self.assert_rejected("amd64", "instead of only x86_64")

    def test_production_build_error_cannot_copy_verified_looking_leftovers(self):
        self.assertEqual(self.verify_bundle(build_status="1"), 1)
        self.assertEqual({file.name for file in self.output.iterdir()}, {"android-verification.json"})
        self.assertIn("production build failed", self.read_json("android-verification.json")["targets"]["arm64"]["error"])

    def test_preview_keeps_its_package_name_and_partial_build_receipt(self):
        self.expected_identity = ("dev.aerove.concord.dev", "2026123005", "0.2.1-pre.6")
        (self.root / "app-x86_64-release.apk").unlink()
        self.assertEqual(self.verify_bundle(channel="pre", build_status="1"), 1)
        manifest = self.read_json("manifest.json")
        self.assertEqual(manifest["checksums"], "AEROVE-Concord-0.2.1-pre.6.2026123005-SHA256SUMS")
        self.assertEqual({item["arch"] for item in manifest["artifacts"]}, {"arm64", "armv7"})
        self.assertTrue(all(item["channel"] == "pre" for item in manifest["artifacts"]))

    def test_distributed_preview_reuses_production_identity_and_prerelease_metadata(self):
        self.expected_identity = ("dev.aerove.concord", "2026123007", "0.2.2-pre.1")
        self.assertEqual(self.verify_bundle(channel="preview", last_distributed="2026123006"), 0)
        manifest = self.read_json("manifest.json")
        report = self.read_json("android-verification.json")
        self.assertEqual((report["applicationId"], report["appEnv"]), ("dev.aerove.concord", "pre"))
        self.assertEqual(report["tag"], "concord-v0.2.2-pre.1+2026123007")
        self.assertEqual(report["minimumReleaseVersion"], "0.2.1")
        self.assertEqual({item["signerSha256"] for item in manifest["artifacts"]}, {SIGNER})
        self.assertEqual({item["channel"] for item in manifest["artifacts"]}, {"preview"})
        self.assertEqual(manifest["checksums"], "AEROVE-Concord-0.2.2-pre.1.2026123007-SHA256SUMS")

    def test_distributed_preview_rejects_reusing_an_install_number(self):
        self.expected_identity = ("dev.aerove.concord", "2026123007", "0.2.2-pre.1")
        self.assertEqual(self.verify_bundle(channel="preview", last_distributed="2026123007"), 1)
        self.assertEqual({file.name for file in self.output.iterdir()}, {"android-verification.json"})

    def test_distributed_preview_with_same_stable_core_cannot_outrank_stable(self):
        self.expected_identity = ("dev.aerove.concord", "2026123007", "0.2.1-pre.9")
        self.assertEqual(self.verify_bundle(channel="preview", last_distributed="2026123006"), 1)
        self.assertEqual({file.name for file in self.output.iterdir()}, {"android-verification.json"})

    def test_distributed_preview_requires_a_newer_core_than_the_verified_stable_version(self):
        self.expected_identity = ("dev.aerove.concord", "2026123009", "0.2.9-pre.1")
        self.assertEqual(
            self.verify_bundle(
                channel="preview", last_distributed="2026123008", minimum_release_version="0.2.10",
            ), 1,
        )
        self.assertEqual({file.name for file in self.output.iterdir()}, {"android-verification.json"})

    def test_stable_cannot_downgrade_previously_released_preview(self):
        self.assertEqual(self.verify_bundle(last_distributed="2026123007"), 1)
        self.assertEqual({file.name for file in self.output.iterdir()}, {"android-verification.json"})


if __name__ == "__main__":
    unittest.main()
