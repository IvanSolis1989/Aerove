import hashlib
import io
import json
import subprocess
import sys
import tempfile
import unittest
import warnings
import zipfile
from pathlib import Path


SCRIPT = Path(__file__).with_name("verify-platform-candidates.py")
VERSION = "0.2.1-pre.6+2026123005"
ASSET_VERSION = "0.2.1-pre.6.2026123005"
PREFIX = f"AEROVE-Concord-{ASSET_VERSION}"
CHECKSUMS = f"{PREFIX}-SHA256SUMS"
COMMIT = "a" * 40
SIGNER = "b" * 64
RUN_ID = 456789
MATRIX = {
    "android": ("android-amd64.apk", "android-arm64.apk", "android-armv7.apk"),
    "windows-amd64": ("windows-amd64-setup.exe", "windows-amd64-portable.zip"),
    "windows-arm64": ("windows-arm64-setup.exe", "windows-arm64-portable.zip"),
    "macos-amd64": ("macos-amd64.dmg",),
    "macos-arm64": ("macos-arm64.dmg",),
    "linux-amd64": ("linux-amd64.deb", "linux-amd64.AppImage", "linux-amd64.rpm"),
    "linux-arm64": ("linux-arm64.deb", "linux-arm64.AppImage", "linux-arm64.rpm"),
}


def package_bytes(suffix, attempt):
    extension = suffix.rsplit(".", 1)[1]
    identity = f"{suffix} artifact attempt {attempt}".encode("ascii")
    if extension in ("apk", "zip"):
        buffer = io.BytesIO()
        with zipfile.ZipFile(buffer, "w") as archive:
            path = "AndroidManifest.xml" if extension == "apk" else "Release/FlClash.exe"
            archive.writestr(path, identity)
            if extension == "apk":
                abi = {"amd64": "x86_64", "arm64": "arm64-v8a", "armv7": "armeabi-v7a"}[suffix.split("-")[1].split(".")[0]]
                for library in (
                    "libconcord.so", "libconcord_tsnet.so", "libcore_jni.so", "libnative.so",
                    "libsqlite3.so", "libapp.so", "libflutter.so", "libdartjni.so",
                ):
                    archive.writestr(f"lib/{abi}/{library}", b"fixture")
        return buffer.getvalue()
    if extension == "dmg":
        return identity + b"koly" + b"\0" * 508
    headers = {
        "exe": b"MZ",
        "deb": b"!<arch>\ndebian-binary",
        "rpm": b"\xed\xab\xee\xdb",
        "AppImage": b"\x7fELF\0\0\0\0AI\x02",
    }
    return headers[extension] + identity


class VerifyPlatformCandidatesTest(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.root = Path(directory.name)
        self.archives = self.root / "archives"
        self.archives.mkdir()
        self.out = self.root / "new-parent" / "verified"
        self.index = self.root / "index.json"
        self.items = []

    def artifact(self, group, attempt=1, suffixes=None, signer=SIGNER, mutate=None):
        identity = len(self.items) + 1
        path = self.archives / f"{identity}.zip"
        receipt = {"commit": COMMIT, "runId": RUN_ID, "runAttempt": attempt, "group": group, "version": VERSION}
        if group == "android":
            receipt["androidSignerSha256"] = signer
        entries, files = [], {}
        for suffix in MATRIX[group] if suffixes is None else suffixes:
            name = f"{PREFIX}-{suffix}"
            os, arch, *form = suffix.rsplit(".", 1)[0].split("-")
            content = package_bytes(suffix, attempt)
            files[name] = content
            entries.append({
                "name": name, "version": ASSET_VERSION, "commit": COMMIT, "channel": "pre",
                "os": os, "arch": arch, "form": form[0] if form else None,
                "size": len(content), "sha256": hashlib.sha256(content).hexdigest(),
            })
        if mutate is not None:
            mutate(entries, files, receipt)
        entries.sort(key=lambda entry: entry["name"])
        sums = "".join(f"{entry['sha256']}  {entry['name']}\n" for entry in entries)
        with zipfile.ZipFile(path, "w") as archive:
            archive.writestr("manifest.json", json.dumps({"checksums": CHECKSUMS, "artifacts": entries}))
            archive.writestr("candidate-receipt.json", json.dumps(receipt))
            archive.writestr(CHECKSUMS, sums.encode("ascii"))
            for name, content in files.items():
                archive.writestr(name, content)
        self.items.append({
            "id": identity, "digest": "sha256:" + hashlib.sha256(path.read_bytes()).hexdigest(),
            "name": f"aerove-platform-{COMMIT}-{RUN_ID}-{group}-a{attempt}", "expired": False,
            "workflow_run": {"id": RUN_ID, "head_sha": COMMIT},
        })
        return identity

    def matrix(self, omit=()):
        for group in MATRIX.keys() - set(omit):
            self.artifact(group)

    def run_script(self, error=None, paginated=False, exclude_android=False):
        document = {"artifacts": self.items}
        if paginated:
            document = [{"artifacts": self.items[:4]}, {"artifacts": self.items[4:]}]
        self.index.write_text(json.dumps(document), encoding="utf-8")
        result = subprocess.run([
            sys.executable, str(SCRIPT), "--version", VERSION, "--commit", COMMIT,
            "--run-id", str(RUN_ID), "--run-attempt", "2", "--artifact-index", str(self.index),
            "--archives", str(self.archives), "--out", str(self.out),
            *( ["--exclude-android"] if exclude_android else [] ),
        ], capture_output=True, text=True, check=False)
        if error is None:
            self.assertEqual(result.returncode, 0, result.stderr)
        else:
            self.assertNotEqual(result.returncode, 0, result.stdout)
            self.assertIn(error, result.stderr)
            self.assertFalse(self.out.exists())

    def test_preserves_all_fifteen_packages_and_records_mixed_attempts(self):
        self.matrix()
        android_old = next(item["id"] for item in self.items if "-android-a1" in item["name"])
        self.artifact("android", attempt=2, suffixes=("android-amd64.apk",), signer="e" * 64)
        newer = self.artifact("linux-amd64", attempt=2, suffixes=("linux-amd64.deb",))
        self.run_script(paginated=True)
        expected = {f"{PREFIX}-{suffix}" for suffixes in MATRIX.values() for suffix in suffixes}
        self.assertEqual({entry.name for entry in self.out.iterdir()},
                         expected | {"manifest.json", "candidate-provenance.json", CHECKSUMS})
        provenance = json.loads((self.out / "candidate-provenance.json").read_bytes())
        self.assertEqual(provenance["androidSignerSha256"], SIGNER)
        entries = {item["name"]: item for item in provenance["artifacts"]}
        self.assertEqual(entries[f"{PREFIX}-linux-amd64.deb"]["artifactId"], newer)
        self.assertEqual(entries[f"{PREFIX}-linux-amd64.deb"]["runAttempt"], 2)
        self.assertEqual(entries[f"{PREFIX}-linux-amd64.rpm"]["runAttempt"], 1)
        for name in expected:
            self.assertEqual(hashlib.sha256((self.out / name).read_bytes()).hexdigest(), entries[name]["sha256"])
            if name.endswith(".apk"):
                self.assertEqual(entries[name]["artifactId"], android_old)
                self.assertEqual(entries[name]["runAttempt"], 1)

    def test_rejects_missing_group(self):
        self.matrix(omit=("macos-amd64",))
        self.run_script("missing candidate artifact groups: macos-amd64")

    def test_rejects_duplicate_group_and_attempt(self):
        self.matrix()
        self.artifact("windows-arm64")
        self.run_script("duplicate artifact name or ID")

    def test_rejects_wrong_commit_or_run_from_actions(self):
        self.matrix()
        self.items[-1]["workflow_run"]["head_sha"] = "c" * 40
        self.run_script("Actions source mismatch")

    def test_rejects_tampered_download(self):
        self.matrix()
        path = self.archives / f"{self.items[-1]['id']}.zip"
        path.write_bytes(path.read_bytes() + b"tampered")
        self.run_script("Actions archive digest mismatch")

    def test_rejects_unlisted_package(self):
        self.matrix(omit=("windows-amd64",))
        self.artifact("windows-amd64", mutate=lambda entries, *_: entries.pop())
        self.run_script("archive packages and manifest entries do not match")

    def test_rejects_duplicate_zip_member(self):
        self.matrix()
        artifact = self.items[-1]
        path = self.archives / f"{artifact['id']}.zip"
        with warnings.catch_warnings(), zipfile.ZipFile(path, "a") as archive:
            warnings.simplefilter("ignore", UserWarning)
            archive.writestr("manifest.json", "{}")
        artifact["digest"] = "sha256:" + hashlib.sha256(path.read_bytes()).hexdigest()
        self.run_script("duplicate archive member: manifest.json")

    def test_rejects_cross_version_even_with_genuine_archive_digest(self):
        self.matrix(omit=("windows-arm64",))
        self.artifact("windows-arm64", mutate=lambda entries, *_: entries[0].update(version="0.2.2-pre.1.123"))
        self.run_script("incorrect package version, channel or source commit")

    def test_rejects_cross_architecture_label(self):
        self.matrix(omit=("linux-arm64",))
        self.artifact("linux-arm64", mutate=lambda entries, *_: entries[0].update(arch="amd64"))
        self.run_script("incorrect package platform, architecture or format")

    def test_rejects_incorrect_package_contents_even_with_matching_digests(self):
        def swap(entries, files, _receipt):
            entry = entries[0]
            wrong = b"\xed\xab\xee\xdbRPM instead of Debian"
            files[entry["name"]] = wrong
            entry.update(size=len(wrong), sha256=hashlib.sha256(wrong).hexdigest())

        self.matrix(omit=("linux-arm64",))
        self.artifact("linux-arm64", mutate=swap)
        self.run_script("package content does not match .deb")

    def test_rejects_incorrect_package_hash_with_consistent_manifest_and_sums(self):
        self.matrix(omit=("macos-amd64",))
        self.artifact("macos-amd64", mutate=lambda entries, *_: entries[0].update(sha256="0" * 64))
        self.run_script("package SHA-256 mismatch")

    def test_refuses_to_combine_android_architectures_from_separate_attempts(self):
        self.matrix(omit=("android",))
        self.artifact("android", suffixes=("android-arm64.apk", "android-armv7.apk"))
        self.artifact("android", attempt=2, suffixes=("android-amd64.apk",))
        self.run_script("Android requires all ABIs in one attempt")

    def test_selects_newer_complete_android_attempt_and_its_rotated_signer(self):
        self.matrix()
        new_signer = "f" * 64
        newer = self.artifact("android", attempt=2, signer=new_signer)
        self.run_script()
        provenance = json.loads((self.out / "candidate-provenance.json").read_bytes())
        self.assertEqual(provenance["androidSignerSha256"], new_signer)
        android = [item for item in provenance["artifacts"] if item["group"] == "android"]
        self.assertEqual(len(android), 3)
        self.assertTrue(all(item["artifactId"] == newer and item["runAttempt"] == 2 for item in android))

    def test_refuses_an_apk_signer_that_disagrees_with_its_own_attempt(self):
        self.matrix(omit=("android",))
        self.artifact("android", mutate=lambda entries, *_: entries[-1].update(signerSha256="f" * 64))
        self.run_script("incorrect Android signing certificate")

    def test_internal_pre_can_publish_the_twelve_desktop_diagnostics_without_android(self):
        self.matrix()
        android = next(item for item in self.items if item["name"].endswith("-android-a1"))
        (self.archives / f"{android['id']}.zip").unlink()
        self.run_script(exclude_android=True)
        self.assertEqual(len([item for item in json.loads((self.out / "manifest.json").read_bytes())["artifacts"]]), 12)
        self.assertFalse(any("-android-" in path.name for path in self.out.iterdir()))


class VerifyStableReleaseTest(unittest.TestCase):
    version = "0.2.1"
    build_version = "0.2.1+2026123006"
    tag = "concord-v0.2.1"
    commit = "c" * 40
    source_tree = "d" * 40
    concord_sha = "e" * 40
    signer = "ae9d3354775c57485842246eeaeba65d24f5918f85ef0e68885c8e4db952f6d6"
    run_id = 987654
    matrix = {
        "android": ("android-amd64.apk", "android-arm64.apk", "android-armv7.apk"),
        "windows-amd64": ("windows-amd64-setup.exe", "windows-amd64-portable.zip"),
        "windows-arm64": ("windows-arm64-setup.exe", "windows-arm64-portable.zip"),
        "macos-amd64": ("macos-amd64.dmg",),
        "macos-arm64": ("macos-arm64.dmg",),
        "linux-amd64": ("linux-amd64.deb", "linux-amd64.AppImage", "linux-amd64.rpm"),
        "linux-arm64": ("linux-arm64.deb", "linux-arm64.AppImage", "linux-arm64.rpm"),
    }
    bundled = {
        "assets/data/GEOSITE.dat": "1" * 64,
        "assets/data/smart-config-kit-concord.js": "2" * 64,
        "assets/data/smart-config-kit-concord.source.json": "3" * 64,
    }

    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.root = Path(directory.name)
        self.archives = self.root / "archives"
        self.archives.mkdir()
        self.out = self.root / "verified"
        self.index = self.root / "index.json"
        self.items = []
        self.channel = "stable"
        self.android_only = False
        self.last_distributed_code = 2026122902

    def release_artifact(self, group, *, attempt=1, channel="stable", mutate_report=None):
        identity = len(self.items) + 1
        path = self.archives / f"{identity}.zip"
        entries, files = [], {}
        for suffix in self.matrix[group]:
            name = f"AEROVE-Concord-{self.version}-{suffix}"
            suffix_stem = suffix.rsplit(".", 1)[0]
            parts = suffix_stem.split("-")
            os_name, arch = parts[0], parts[1]
            form = parts[2] if len(parts) == 3 else None
            content = package_bytes(suffix, attempt)
            files[name] = content
            entry = {
                "name": name,
                "size": len(content),
                "sha256": hashlib.sha256(content).hexdigest(),
                "version": self.version,
                "channel": channel,
                "os": os_name,
                "arch": arch,
                "form": form,
                "commit": self.commit,
            }
            if group == "android":
                entry["signerSha256"] = self.signer
            entries.append(entry)
        sums_name = f"AEROVE-Concord-{self.version}-SHA256SUMS"
        sums = "".join(f"{entry['sha256']}  {entry['name']}\n" for entry in sorted(entries, key=lambda item: item["name"]))
        receipt = {
            "commit": self.commit,
            "version": self.version,
            "buildVersion": self.build_version,
            "channel": channel,
            "tag": self.tag,
            "group": group,
            "runId": self.run_id,
            "runAttempt": attempt,
        }
        if group == "android":
            receipt["androidSignerSha256"] = self.signer
            targets = {}
            for entry in entries:
                arch = entry["arch"]
                abi = {"amd64": "x86_64", "arm64": "arm64-v8a", "armv7": "armeabi-v7a"}[arch]
                targets[arch] = {
                    "abi": {"amd64": "x86_64", "arm64": "arm64-v8a", "armv7": "armeabi-v7a"}[arch],
                    "flutterOutput": f"app-{abi}-release.apk",
                    "verified": True,
                    "name": entry["name"],
                    "sha256": entry["sha256"],
                    "nativeLibraries": sorted(f"lib/{abi}/{library}" for library in (
                        "libconcord.so", "libconcord_tsnet.so", "libcore_jni.so", "libnative.so",
                        "libsqlite3.so", "libapp.so", "libflutter.so", "libdartjni.so",
                    )),
                    "bundledAssetSha256": self.bundled,
                }
            report = {
                "source": self.commit,
                "tree": self.source_tree,
                "concord": self.concord_sha,
                "applicationId": "dev.aerove.concord",
                "versionName": self.build_version.split("+", 1)[0],
                "versionCode": self.build_version.rsplit("+", 1)[1],
                "signerSha256": self.signer,
                "channel": channel,
                "appEnv": "stable" if channel == "stable" else "pre",
                "tag": self.tag,
                "lastDistributedVersionCode": str(self.last_distributed_code),
                "buildExitCode": 0,
                "sourceExitCode": 0,
                "targets": targets,
                "bundledAssetSha256": self.bundled,
            }
            if channel == "preview":
                report["minimumReleaseVersion"] = "0.2.1"
            if mutate_report is not None:
                mutate_report(report)
        with zipfile.ZipFile(path, "w") as archive:
            archive.writestr("manifest.json", json.dumps({"checksums": sums_name, "artifacts": entries}))
            archive.writestr("release-group-receipt.json", json.dumps(receipt))
            archive.writestr(sums_name, sums.encode("ascii"))
            for name, content in files.items():
                archive.writestr(name, content)
            if group == "android":
                archive.writestr("android-verification.json", json.dumps(report))
            if group.startswith("windows-"):
                setup = next(name for name in files if name.endswith("-setup.exe"))
                archive.writestr(f"evidence/{setup[:-4]}.windows-setup.json", "{}")
        self.items.append({
            "id": identity,
            "digest": "sha256:" + hashlib.sha256(path.read_bytes()).hexdigest(),
            "name": f"aerove-platform-{self.commit}-{self.run_id}-{group}-a{attempt}",
            "expired": False,
            "workflow_run": {"id": self.run_id, "head_sha": self.commit},
        })

    def run_release(self, expected_error=None):
        self.index.write_text(json.dumps({"artifacts": self.items}), encoding="utf-8")
        result = subprocess.run([
            sys.executable, str(SCRIPT), "--channel", self.channel, "--version", self.version,
            "--build-version", self.build_version, "--release-tag", self.tag,
            "--expected-android-signer", self.signer, "--last-distributed-version-code", str(self.last_distributed_code),
            "--source-tree", self.source_tree, "--concord-sha", self.concord_sha,
            "--commit", self.commit, "--run-id", str(self.run_id), "--run-attempt", "2",
            "--artifact-index", str(self.index), "--archives", str(self.archives), "--out", str(self.out),
            *( ["--android-only"] if self.android_only else [] ),
        ], capture_output=True, text=True, check=False)
        if expected_error is None:
            self.assertEqual(result.returncode, 0, result.stderr)
        else:
            self.assertNotEqual(result.returncode, 0, result.stdout)
            self.assertIn(expected_error, result.stderr)
            self.assertFalse(self.out.exists())

    def test_collects_exact_fifteen_stable_packages_and_future_identity_inputs(self):
        for group in self.matrix:
            self.release_artifact(group)
        self.run_release()
        releases = self.out / "release-assets"
        package_names = {name for suffixes in self.matrix.values() for name in (f"AEROVE-Concord-{self.version}-{suffix}" for suffix in suffixes)}
        self.assertEqual({path.name for path in releases.iterdir()}, package_names | {f"AEROVE-Concord-{self.version}-SHA256SUMS", "BUILD_INFO.json"})
        self.assertEqual(len(package_names), 15)
        self.assertFalse(any(path.name.endswith("windows-setup.json") for path in releases.iterdir()))
        build_info = json.loads((releases / "BUILD_INFO.json").read_bytes())
        self.assertEqual(build_info["applicationId"], "dev.aerove.concord")
        self.assertEqual(build_info["signerSha256"], self.signer)
        self.assertEqual(build_info["versionName"], "0.2.1")
        self.assertEqual(build_info["versionCode"], 2026123006)
        self.assertIs(type(build_info["versionCode"]), int)
        self.assertEqual(build_info["abi"], "arm64-v8a")
        self.assertEqual(build_info["originalBuildFilename"], "app-arm64-v8a-release.apk")
        self.assertEqual(build_info["source"], self.commit)
        self.assertEqual(build_info["tree"], self.source_tree)
        self.assertEqual(build_info["workflowRun"], str(self.run_id))
        self.assertEqual(build_info["concordSha"], self.concord_sha)
        self.assertEqual(build_info["bundledAssets"], self.bundled)
        self.assertEqual(len(build_info["androidApks"]), 3)
        for apk in build_info["androidApks"]:
            self.assertEqual(
                hashlib.sha256((releases / apk["filename"]).read_bytes()).hexdigest(),
                apk["sha256"],
            )
        next_code = build_info["versionCode"] + 1
        next_signer = build_info["signerSha256"]
        self.assertGreater(next_code, build_info["versionCode"])
        self.assertEqual(next_signer, self.signer)
        verification = self.out / "verification"
        manifest = json.loads((verification / "manifest.json").read_bytes())
        self.assertEqual(len(manifest["artifacts"]), 15)
        self.assertTrue((verification / "android-verification.json").is_file())

    def test_rejects_pre_channel_assets_in_stable_release(self):
        for group in self.matrix:
            self.release_artifact(group, channel="pre" if group == "android" else "stable")
        self.run_release("release group receipt differs")

    def test_rejects_native_library_evidence_that_differs_from_the_apks(self):
        self.release_artifact(
            "android",
            mutate_report=lambda report: report["targets"]["amd64"]["nativeLibraries"].append("lib/x86_64/libunexpected.so"),
        )
        for group in tuple(self.matrix)[1:]:
            self.release_artifact(group)
        self.run_release("Android native library evidence differs from APK contents")

    def test_trusted_preview_requires_a_version_above_stable_and_keeps_android_only(self):
        self.channel = "preview"
        self.android_only = True
        self.version = "0.2.2-pre.1.2026123007"
        self.build_version = "0.2.2-pre.1+2026123007"
        self.tag = "concord-v0.2.2-pre.1+2026123007"
        self.last_distributed_code = 2026123006
        self.release_artifact("android", channel="preview")
        self.run_release()
        releases = self.out / "release-assets"
        self.assertEqual(len([path for path in releases.iterdir() if path.suffix == ".apk"]), 3)
        self.assertEqual(json.loads((releases / "BUILD_INFO.json").read_bytes())["channel"], "preview")
        self.assertFalse(any(path.suffix in {".exe", ".dmg", ".deb", ".rpm"} for path in releases.iterdir()))

    def test_rejects_preview_on_the_stable_version_line(self):
        self.channel = "preview"
        self.android_only = True
        self.version = "0.2.1-pre.7.2026123007"
        self.build_version = "0.2.1-pre.7+2026123007"
        self.tag = "concord-v0.2.1-pre.7+2026123007"
        self.last_distributed_code = 2026123006
        self.release_artifact("android", channel="preview")
        self.run_release("trusted preview version must rank above the current stable release")


if __name__ == "__main__":
    unittest.main()
