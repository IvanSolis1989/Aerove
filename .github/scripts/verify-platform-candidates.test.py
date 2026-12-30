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
VERSION = "0.2.1-pre.5+2026123004"
ASSET_VERSION = "0.2.1-pre.5.2026123004"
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

    def run_script(self, error=None, paginated=False):
        document = {"artifacts": self.items}
        if paginated:
            document = [{"artifacts": self.items[:4]}, {"artifacts": self.items[4:]}]
        self.index.write_text(json.dumps(document), encoding="utf-8")
        result = subprocess.run([
            sys.executable, str(SCRIPT), "--version", VERSION, "--commit", COMMIT,
            "--run-id", str(RUN_ID), "--run-attempt", "2", "--artifact-index", str(self.index),
            "--archives", str(self.archives), "--out", str(self.out),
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


if __name__ == "__main__":
    unittest.main()
