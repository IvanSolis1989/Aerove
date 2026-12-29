"""Verify the release-shaped Android candidate from a single debug-signed split build."""

import hashlib
import json
from pathlib import Path
import re
import shutil
import struct
import subprocess
import sys
import tempfile
import zipfile


APP = "apps/aerove-concord"
APPLICATION_ID = "dev.aerove.concord.dev"
TARGETS = {
    "arm64": ("arm64-v8a", "android_arm64", 2, 183),
    "armv7": ("armeabi-v7a", "android_arm", 1, 40),
    "amd64": ("x86_64", "android_x64", 2, 62),
}
SCRIPT_ASSETS = (
    "assets/data/smart-config-kit-concord.js",
    "assets/data/smart-config-kit-concord.source.json",
)
NATIVE_ASSETS = {
    "package:native/src/rust/frb_generated.io.dart": ["absolute", "libnative.so"],
    "package:sqlite3/src/ffi/libsqlite3.g.dart": ["absolute", "libsqlite3.so"],
}
EXPORTS = {
    "libconcord.so": {"concord_open_callback", "concord_send", "concord_adopt_fd"},
    "libconcord_tsnet.so": {"cts_abi_version", "cts_start"},
    "libcore_jni.so": {"JNI_OnLoad"},
    "libnative.so": {"frb_get_rust_content_hash", "frb_dart_fn_deliver_output"},
    "libsqlite3.so": {"sqlite3_open_v2"},
}
REQUIRED_LIBRARIES = set(EXPORTS) | {"libapp.so", "libflutter.so", "libdartjni.so"}


def run_text(*args):
    result = subprocess.run(args, capture_output=True, text=True, encoding="utf-8", errors="replace", check=False)
    if result.returncode:
        detail = result.stderr.strip() or result.stdout.strip()
        raise ValueError(f"{Path(args[0]).name} exited {result.returncode}: {detail}")
    return result.stdout


def application_tuple(badging):
    match = re.search(
        r"^package: name='([^']+)' versionCode='([0-9]+)' versionName='([^']+)'", badging, re.M,
    )
    if match is None:
        raise ValueError("aapt did not report the package and version")
    return match.groups()


def signer_digest(signature):
    counts = re.findall(r"^Number of signers: ([0-9]+)\s*$", signature, re.M)
    certificates = [line for line in signature.splitlines() if " certificate SHA-256 digest:" in line]
    if counts != ["1"] or len(certificates) != 1:
        raise ValueError("APK must have exactly one signing certificate")
    match = re.fullmatch(r"(?:Signer #1|V2 Signer:) certificate SHA-256 digest: ([a-fA-F0-9]{64})\s*", certificates[0])
    if match is None:
        raise ValueError("apksigner did not report a recognized certificate digest")
    return match[1].lower()


def file_sha256(path):
    with path.open("rb") as file:
        return hashlib.file_digest(file, "sha256").hexdigest()


def verify_exports(archive, abi, readelf, scratch):
    with tempfile.TemporaryDirectory(prefix="elf-", dir=scratch) as work:
        for library, expected in EXPORTS.items():
            file = Path(work) / library
            with archive.open(f"lib/{abi}/{library}") as packaged, file.open("wb") as extracted:
                shutil.copyfileobj(packaged, extracted)
            symbols = run_text(readelf, "--wide", "--dyn-syms", file)
            defined = set()
            for line in symbols.splitlines():
                fields = line.split()
                if len(fields) >= 8 and re.fullmatch(r"[0-9]+:", fields[0]) and fields[6] != "UND":
                    defined.add(fields[7].split("@", 1)[0])
            if missing := sorted(expected - defined):
                raise ValueError(f"{library} is missing dynamic exports: {', '.join(missing)}")
            if library == "libcore_jni.so":
                dynamic = run_text(readelf, "--wide", "--dynamic", file)
                if not re.search(r"\(NEEDED\).*\[libconcord\.so\]", dynamic):
                    raise ValueError("libcore_jni.so does not link to libconcord.so")


def verify_package(archive, target, expected_assets):
    abi, asset_target, elf_class, machine = target
    entries = [entry.filename for entry in archive.infolist() if not entry.is_dir()]
    if len(entries) != len(set(entries)):
        raise ValueError("APK contains duplicate entries")
    library_paths = sorted(name for name in entries if name.startswith("lib/"))
    matching = re.compile(rf"lib/{re.escape(abi)}/([^/]+\.so)")
    names = set()
    for path in library_paths:
        match = matching.fullmatch(path)
        if match is None:
            raise ValueError(f"Unexpected native library path: {path}")
        names.add(match[1])
        with archive.open(path) as library:
            header = library.read(20)
        if len(header) < 20 or header[:6] != b"\x7fELF" + bytes((elf_class, 1)) or (
            struct.unpack_from("<HH", header, 16) != (3, machine)
        ):
            raise ValueError(f"Wrong ELF type, class or machine: {path}")
    if missing := sorted(REQUIRED_LIBRARIES - names):
        raise ValueError(f"Missing native libraries: {', '.join(missing)}")

    native = json.loads(archive.read("assets/flutter_assets/NativeAssetsManifest.json"))
    mapping = native["native-assets"][asset_target]
    for package, target_library in NATIVE_ASSETS.items():
        if mapping.get(package) != target_library:
            raise ValueError(f"Native asset {package} does not map to {target_library[1]} for {asset_target}")

    for asset, original in expected_assets.items():
        if archive.read(f"assets/flutter_assets/{asset}") != original:
            raise ValueError(f"Packaged {asset} differs from the fixed source")
    return library_paths


def verify_apk(apk, target, version, code, expected_signer, expected_assets, tools, readelf, scratch):
    abi = target[0]
    badging = run_text(tools / "aapt", "dump", "badging", apk)
    actual = application_tuple(badging)
    expected = (APPLICATION_ID, code, version)
    if actual != expected:
        raise ValueError(f"Wrong application ID or version: {actual!r}, expected {expected!r}")
    reported = {
        item for line in badging.splitlines() if line.startswith(("native-code:", "alt-native-code:"))
        for item in re.findall(r"'([^']+)'", line)
    }
    if reported != {abi}:
        raise ValueError(f"aapt reported {sorted(reported)} instead of only {abi}")
    signature = run_text(tools / "apksigner", "verify", "--verbose", "--print-certs", apk)
    if signer_digest(signature) != expected_signer:
        raise ValueError("APK is not signed with this job's candidate certificate")
    with zipfile.ZipFile(apk) as archive:
        libraries = verify_package(archive, target, expected_assets)
        verify_exports(archive, abi, readelf, scratch)
    return libraries


def write_json(path, data):
    path.write_text(json.dumps(data, indent=2) + "\n", encoding="utf-8")


def main(args):
    sha, core, apk_dir, output, version, code, file_version, certificate, tools, readelf, build_status, source_status = args
    apk_dir, output, certificate, tools = map(Path, (apk_dir, output, certificate, tools))
    expected_signer = file_sha256(certificate)
    report = {
        "source": sha, "tree": run_text("git", "rev-parse", f"{sha}^{{tree}}").strip(), "concord": core,
        "applicationId": APPLICATION_ID, "versionName": version, "versionCode": code,
        "signerSha256": expected_signer, "buildExitCode": int(build_status),
        "sourceExitCode": int(source_status), "targets": {},
    }
    artifacts = []
    expected_assets = {}
    global_error = None
    if source_status != "0":
        global_error = "Tracked Android build inputs differ from the fixed checkout"
    else:
        for asset in SCRIPT_ASSETS:
            blob = subprocess.run(["git", "show", f"{sha}:{APP}/{asset}"], capture_output=True, check=False)
            if blob.returncode or not blob.stdout:
                global_error = f"The fixed checkout has no usable {asset}: {blob.stderr.decode(errors='replace')}"
                break
            expected_assets[asset] = blob.stdout
    report["bundledAssetSha256"] = {asset: hashlib.sha256(data).hexdigest() for asset, data in expected_assets.items()}

    for arch, target in TARGETS.items():
        abi = target[0]
        apk = apk_dir / f"app-{abi}-release.apk"
        evidence = report["targets"][arch] = {"abi": abi, "flutterOutput": apk.name, "verified": False}
        try:
            if global_error:
                raise ValueError(global_error)
            if not apk.is_file():
                raise ValueError(f"Flutter did not produce {apk.name}")
            libraries = verify_apk(apk, target, version, code, expected_signer, expected_assets, tools, readelf, certificate.parent)
        except (KeyError, OSError, RuntimeError, ValueError, zipfile.BadZipFile) as error:
            evidence["error"] = str(error)
            print(f"Android {arch}: {error}", file=sys.stderr)
            continue

        name = f"AEROVE-Concord-{file_version}-android-{arch}.apk"
        destination = output / name
        shutil.copyfile(apk, destination)
        digest = file_sha256(destination)
        evidence.update({"verified": True, "name": name, "sha256": digest, "nativeLibraries": libraries})
        artifacts.append({
            "name": name, "sha256": digest, "size": destination.stat().st_size,
            "version": file_version, "channel": "pre", "os": "android", "arch": arch, "form": None,
            "commit": sha, "signerSha256": expected_signer,
        })

    artifacts.sort(key=lambda item: item["name"])
    checksums = f"AEROVE-Concord-{file_version}-SHA256SUMS"
    (output / checksums).write_text(
        "".join(f"{item['sha256']}  {item['name']}\n" for item in artifacts), encoding="utf-8",
    )
    write_json(output / "manifest.json", {"checksums": checksums, "artifacts": artifacts})
    write_json(output / "android-verification.json", report)
    return 0 if build_status == "0" and len(artifacts) == len(TARGETS) else 1


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
