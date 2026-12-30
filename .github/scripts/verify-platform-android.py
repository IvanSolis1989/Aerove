"""Verify each APK from a single Android split build before packaging."""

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
APPLICATION_ID = "dev.aerove.concord"
PRODUCTION_SIGNER = "ae9d3354775c57485842246eeaeba65d24f5918f85ef0e68885c8e4db952f6d6"
TARGETS = {
    "arm64": ("arm64-v8a", "android_arm64", 2, 183),
    "armv7": ("armeabi-v7a", "android_arm", 1, 40),
    "amd64": ("x86_64", "android_x64", 2, 62),
}
SCRIPT_ASSETS = (
    "assets/data/smart-config-kit-concord.js",
    "assets/data/smart-config-kit-concord.source.json",
)
DATA_DIRECTORY = "assets/data/"
REQUIRED_PRODUCTION_ASSETS = {*SCRIPT_ASSETS, f"{DATA_DIRECTORY}GEOSITE.dat"}
APK_FLUTTER_ASSETS = "assets/flutter_assets/"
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


def production_asset_paths(sha):
    prefix = f"{APP}/{DATA_DIRECTORY}"
    listing = run_text("git", "ls-tree", "-r", "-z", sha, "--", prefix)
    paths = set()
    for entry in listing.split("\0"):
        if not entry:
            continue
        metadata, path = entry.split("\t", 1)
        mode, kind, _ = metadata.split()
        if mode not in ("100644", "100755") or kind != "blob" or not path.startswith(prefix):
            raise ValueError(f"Not a regular Android release asset: {path}")
        asset = path.removeprefix(f"{APP}/")
        if asset.lower().endswith((".mmdb", ".metadb")):
            raise ValueError(f"Runtime-only MMDB must not be bundled: {asset}")
        paths.add(asset)
    if missing := sorted(REQUIRED_PRODUCTION_ASSETS - paths):
        raise ValueError(f"Fixed source is missing Android release assets: {', '.join(missing)}")
    return sorted(paths)


def verify_package(archive, target, expected_assets, *, complete_data_directory=False):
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

    if complete_data_directory:
        packaged_paths = {
            name.removeprefix(APK_FLUTTER_ASSETS)
            for name in entries
            if name.startswith(f"{APK_FLUTTER_ASSETS}{DATA_DIRECTORY}")
        }
        if packaged_paths != expected_assets.keys():
            missing = sorted(expected_assets.keys() - packaged_paths)
            extra = sorted(packaged_paths - expected_assets.keys())
            raise ValueError(f"APK data assets differ from fixed source: missing={missing}, unexpected={extra}")

    packaged_assets = {}
    for asset, expected_digest in expected_assets.items():
        with archive.open(f"{APK_FLUTTER_ASSETS}{asset}") as packaged:
            packaged_assets[asset] = hashlib.file_digest(packaged, "sha256").hexdigest()
        if packaged_assets[asset] != expected_digest:
            raise ValueError(f"Packaged {asset} differs from the fixed source")
    return library_paths, packaged_assets


def verify_apk(
    apk, target, expected_identity, expected_signer, expected_assets, tools, readelf, scratch,
    *, complete_data_directory=False,
):
    abi = target[0]
    badging = run_text(tools / "aapt", "dump", "badging", apk)
    actual = application_tuple(badging)
    if actual != expected_identity:
        raise ValueError(f"Wrong application ID or version: {actual!r}, expected {expected_identity!r}")
    reported = {
        item for line in badging.splitlines() if line.startswith(("native-code:", "alt-native-code:"))
        for item in re.findall(r"'([^']+)'", line)
    }
    if reported != {abi}:
        raise ValueError(f"aapt reported {sorted(reported)} instead of only {abi}")
    signature = run_text(tools / "apksigner", "verify", "--verbose", "--print-certs", apk)
    if signer_digest(signature) != expected_signer:
        raise ValueError("APK signer does not match the verified certificate")
    with zipfile.ZipFile(apk) as archive:
        result = verify_package(archive, target, expected_assets, complete_data_directory=complete_data_directory)
        verify_exports(archive, abi, readelf, scratch)
    return result


def write_json(path, data):
    path.write_text(json.dumps(data, indent=2) + "\n", encoding="utf-8")


def write_bundle(output, file_version, verified, report):
    entries = []
    for apk, entry in verified:
        destination = output / entry["name"]
        shutil.copyfile(apk, destination)
        if file_sha256(destination) != entry["sha256"]:
            raise ValueError(f"Copied APK differs from the verified file: {destination.name}")
        entries.append(entry)

    entries.sort(key=lambda item: item["name"])
    checksums = f"AEROVE-Concord-{file_version}-SHA256SUMS"
    (output / checksums).write_text(
        "".join(f"{item['sha256']}  {item['name']}\n" for item in entries), encoding="utf-8",
    )
    write_json(output / "manifest.json", {"checksums": checksums, "artifacts": entries})
    write_json(output / "android-verification.json", report)


def preview_above_stable(version, stable_version):
    core = r"([0-9]+)\.([0-9]+)\.([0-9]+)"
    preview = re.fullmatch(rf"{core}-pre\.[0-9]+", version)
    stable = re.fullmatch(core, stable_version)
    if preview is None or stable is None:
        return False
    floor = max((0, 2, 1), tuple(map(int, stable.groups())))
    return tuple(map(int, preview.groups())) > floor


def authorized_version(channel, version, code, file_version, tag, last_distributed, minimum_release_version):
    if not re.fullmatch(r"[1-9][0-9]{0,9}", code) or not re.fullmatch(
        r"[1-9][0-9]{0,9}", last_distributed,
    ):
        return False
    if not (2026122902 <= int(last_distributed) < int(code) <= 2147483647):
        return False
    if channel == "stable":
        return (version, code, file_version, tag) == ("0.2.1", "2026123007", "0.2.1", "concord-v0.2.1")
    return (
        preview_above_stable(version, minimum_release_version)
        and file_version == f"{version}.{code}"
        and tag == f"concord-v{version}+{code}"
    )


def main(args):
    sha, core, apk_dir, output, version, code, file_version, certificate, tools, readelf, build_status, source_status = args[:12]
    channel, tag, last_distributed, minimum_release_version = args[12:] or (
        "pre", f"concord-v{version}+{code}", "", "",
    )
    if channel not in ("pre", "preview", "stable"):
        raise ValueError("Unknown Android build channel")
    trusted = channel != "pre"
    application_id = APPLICATION_ID if trusted else f"{APPLICATION_ID}.dev"
    expected_identity = (application_id, code, version)
    apk_dir, output, certificate, tools = map(Path, (apk_dir, output, certificate, tools))
    certificate_digest = file_sha256(certificate)
    expected_signer = PRODUCTION_SIGNER if trusted else certificate_digest
    report = {
        "source": sha, "tree": run_text("git", "rev-parse", f"{sha}^{{tree}}").strip(), "concord": core,
        "channel": channel, "tag": tag,
        "appEnv": "stable" if channel == "stable" else "pre",
        "applicationId": application_id, "versionName": version, "versionCode": code,
        "signerSha256": expected_signer, "buildExitCode": int(build_status),
        "sourceExitCode": int(source_status), "targets": {},
    }
    if trusted:
        report["lastDistributedVersionCode"] = last_distributed
    if channel == "preview":
        report["minimumReleaseVersion"] = minimum_release_version
    verified = []
    expected_assets = {}
    global_error = None
    if source_status != "0":
        global_error = "Tracked Android build inputs differ from the fixed checkout"
    elif trusted and (
        not authorized_version(channel, version, code, file_version, tag, last_distributed, minimum_release_version)
        or certificate_digest != expected_signer
    ):
        global_error = "Android distribution version, tag, upgrade number or signer does not match the authorization"
    elif trusted and build_status != "0":
        global_error = "The Android production build failed"
    else:
        try:
            assets = production_asset_paths(sha) if trusted else SCRIPT_ASSETS
            for asset in assets:
                blob = subprocess.run(["git", "show", f"{sha}:{APP}/{asset}"], capture_output=True, check=False)
                if blob.returncode or not blob.stdout:
                    raise ValueError(f"The fixed checkout has no usable {asset}: {blob.stderr.decode(errors='replace')}")
                expected_assets[asset] = hashlib.sha256(blob.stdout).hexdigest()
        except (OSError, ValueError) as error:
            global_error = str(error)
    report["bundledAssetSha256"] = expected_assets

    for arch, target in TARGETS.items():
        abi = target[0]
        apk = apk_dir / f"app-{abi}-release.apk"
        evidence = report["targets"][arch] = {"abi": abi, "flutterOutput": apk.name, "verified": False}
        try:
            if global_error:
                raise ValueError(global_error)
            if not apk.is_file():
                raise ValueError(f"Flutter did not produce {apk.name}")
            libraries, packaged_assets = verify_apk(
                apk, target, expected_identity, expected_signer, expected_assets, tools, readelf, certificate.parent,
                complete_data_directory=trusted,
            )
            digest = file_sha256(apk)
            size = apk.stat().st_size
        except (KeyError, OSError, RuntimeError, ValueError, zipfile.BadZipFile) as error:
            evidence["error"] = str(error)
            print(f"Android {arch}: {error}", file=sys.stderr)
            continue

        name = f"AEROVE-Concord-{file_version}-android-{arch}.apk"
        evidence.update({
            "verified": True, "name": name, "sha256": digest, "nativeLibraries": libraries,
            "bundledAssetSha256": packaged_assets,
        })
        verified.append((apk, {
            "name": name, "sha256": digest, "size": size,
            "version": file_version, "channel": channel, "os": "android", "arch": arch, "form": None,
            "commit": sha, "signerSha256": expected_signer,
        }))

    success = build_status == "0" and len(verified) == len(TARGETS)
    if not trusted:
        write_bundle(output, file_version, verified, report)
    elif not success:
        write_json(output / "android-verification.json", report)
    else:
        with tempfile.TemporaryDirectory(prefix="android-bundle-", dir=output.parent) as work:
            bundle = Path(work) / "packages"
            bundle.mkdir()
            write_bundle(bundle, file_version, verified, report)
            output.rmdir()
            bundle.rename(output)
    return 0 if success else 1


if __name__ == "__main__":
    if sys.argv[1:2] == ["--check-preview-baseline"]:
        if len(sys.argv) == 4 and preview_above_stable(*sys.argv[2:]):
            raise SystemExit(0)
        print("The trusted Android preview must rank above the verified stable version.", file=sys.stderr)
        raise SystemExit(2)
    raise SystemExit(main(sys.argv[1:]))
