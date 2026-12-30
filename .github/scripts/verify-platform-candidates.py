#!/usr/bin/env python3
"""Collect verified candidate ZIPs downloaded by ID from one Actions run."""

import argparse
import hashlib
import io
import json
import re
import stat
import tempfile
import zipfile
from dataclasses import dataclass
from pathlib import Path


PREFIX = "AEROVE-Concord"
MANIFEST = "manifest.json"
RECEIPT = "candidate-receipt.json"
PROVENANCE = "candidate-provenance.json"
RELEASE_RECEIPT = "release-group-receipt.json"
ANDROID_VERIFICATION = "android-verification.json"
ANDROID_VERIFICATION_PATH = ANDROID_VERIFICATION
PRODUCTION_SIGNER_SHA256 = "ae9d3354775c57485842246eeaeba65d24f5918f85ef0e68885c8e4db952f6d6"
PRODUCTION_APPLICATION_ID = "dev.aerove.concord"
REQUIRED_ANDROID_LIBRARIES = {
    "libconcord.so", "libconcord_tsnet.so", "libcore_jni.so", "libnative.so",
    "libsqlite3.so", "libapp.so", "libflutter.so", "libdartjni.so",
}
SHA256 = re.compile(r"[0-9a-f]{64}")
ARTIFACT_NAME = re.compile(
    r"aerove-platform-([0-9a-f]{40})-([1-9][0-9]*)-"
    r"(android|(?:windows|macos|linux)-(?:amd64|arm64))-a([1-9][0-9]*)"
)
BLOCK_SIZE = 1024 * 1024
PACKAGE_FIELDS = ("name", "sha256", "size", "version", "channel", "os", "arch", "form", "commit")


class VerificationError(ValueError):
    pass


@dataclass(frozen=True)
class Origin:
    name: str
    artifact_id: int
    archive_digest: str
    group: str
    attempt: int


def require(condition, message):
    if not condition:
        raise VerificationError(message)


def strict_object(pairs):
    result = {}
    for key, value in pairs:
        require(key not in result, f"duplicate JSON key: {key}")
        result[key] = value
    return result


def read_json(data):
    return json.loads(data, object_pairs_hook=strict_object)


def sha256_stream(source, target=None):
    digest = hashlib.sha256()
    while block := source.read(BLOCK_SIZE):
        digest.update(block)
        if target is not None:
            target.write(block)
    return digest.hexdigest()


def expected_assets(version, *, android=True, android_only=False):
    # Same suffixes as releaseAssetName and the packaging target plans.
    groups = {}
    targets = {
        "android": [("apk", None)],
        "windows": [("exe", "setup"), ("zip", "portable")],
        "macos": [("dmg", None)],
        "linux": [("deb", None), ("AppImage", None), ("rpm", None)],
    }
    for os, types in targets.items():
        if os == "android" and not android:
            continue
        if os != "android" and android_only:
            continue
        arches = ("amd64", "arm64", "armv7") if os == "android" else ("amd64", "arm64")
        for arch in arches:
            group = os if os == "android" else f"{os}-{arch}"
            assets = groups.setdefault(group, {})
            for extension, form in types:
                suffix = f"-{form}" if form else ""
                name = f"{PREFIX}-{version}-{os}-{arch}{suffix}.{extension}"
                assets[name] = {"os": os, "arch": arch, "form": form}
    return groups


def stable_version_inputs(args):
    require(args.channel in ("stable", "preview"), "release channel must be stable or preview")
    parsed = re.fullmatch(r"(?P<base>[0-9]+\.[0-9]+\.[0-9]+(?:-pre\.[1-9][0-9]*)?)\+(?P<build>[1-9][0-9]*)", args.build_version)
    require(parsed is not None, "invalid full build version")
    app_version = parsed["base"]
    build_number = parsed["build"]
    if args.channel == "stable":
        require(args.version == app_version == "0.2.1" and args.build_version == "0.2.1+2026123006", "stable collector is pinned to AEROVE 0.2.1+2026123006")
        require(args.release_tag == "concord-v0.2.1", "stable release tag must be concord-v0.2.1")
        require(not args.android_only, "stable release requires the complete platform set")
    else:
        require("-pre." in app_version and args.version == f"{app_version}.{build_number}" and args.android_only, "trusted preview collector requires a prerelease file version and Android-only mode")
        require(args.release_tag == f"concord-v{args.build_version}", "preview release tag does not match the full build version")
        require(re.fullmatch(r"[0-9]+\.[0-9]+\.[0-9]+", args.minimum_release_version), "invalid minimum stable release version")
        minimum = tuple(int(part) for part in args.minimum_release_version.split("."))
        version_core = tuple(int(part) for part in app_version.split("-", 1)[0].split("."))
        require(len(minimum) == 3 and len(version_core) == 3 and version_core > minimum, "trusted preview version must rank above the current stable release")
    require(args.expected_android_signer == PRODUCTION_SIGNER_SHA256, "expected Android signer is not the production certificate pin")
    require(re.fullmatch(r"[0-9a-f]{40}", args.source_tree), "expected a full lowercase source tree SHA")
    require(re.fullmatch(r"[0-9a-f]{40}", args.concord_sha), "expected a full lowercase Concord gitlink SHA")
    require(args.last_distributed_version_code > 0, "last distributed Android versionCode must be positive")
    require(int(build_number) > args.last_distributed_version_code, "Android build number must exceed the last distributed versionCode")
    return app_version, build_number


def expected_release_assets(version, *, android_only=False):
    groups = expected_assets(version, android=True, android_only=android_only)
    return groups


def read_release_group(archive, origin, expected, checksums, args, build_number):
    files = {}
    evidence_name = None
    if origin.group.startswith("windows-"):
        setup_name = next(name for name in expected if name.endswith("-setup.exe"))
        evidence_name = f"evidence/{setup_name[:-4]}.windows-setup.json"
    allowed = {MANIFEST, RELEASE_RECEIPT, checksums, *expected}
    if origin.group == "android":
        allowed.add(ANDROID_VERIFICATION_PATH)
    if evidence_name is not None:
        allowed.add(evidence_name)
    for member in archive.infolist():
        name = member.filename
        kind = stat.S_IFMT(member.external_attr >> 16)
        require(name in allowed, f"unexpected archive member: {name}")
        require(name == member.orig_filename and not member.is_dir() and kind in (0, stat.S_IFREG), f"not a regular package or receipt: {name}")
        require(not member.flag_bits & 1, f"encrypted archive member: {name}")
        require(name not in files, f"duplicate archive member: {name}")
        files[name] = member
    for name in (MANIFEST, RELEASE_RECEIPT, checksums, *expected):
        require(name in files, f"missing archive member: {name}")
    if origin.group == "android":
        require(ANDROID_VERIFICATION_PATH in files, f"missing archive member: {ANDROID_VERIFICATION_PATH}")
    if evidence_name is not None:
        require(evidence_name in files, f"missing Windows setup evidence: {evidence_name}")
        evidence = read_json(archive.read(files[evidence_name]))
        require(isinstance(evidence, dict), "Windows setup evidence must be a JSON object")

    receipt = read_json(archive.read(files[RELEASE_RECEIPT]))
    identity = {
        "commit": args.commit,
        "version": args.version,
        "buildVersion": args.build_version,
        "channel": args.channel,
        "tag": args.release_tag,
        "group": origin.group,
        "runId": args.run_id,
        "runAttempt": origin.attempt,
    }
    signer = None
    if origin.group == "android":
        signer = receipt.get("androidSignerSha256")
        require(signer == args.expected_android_signer, "release receipt Android signer differs from production pin")
        identity["androidSignerSha256"] = signer
    require(receipt == identity, "release group receipt differs from the expected source, version, channel, tag or run")
    require(type(receipt["runId"]) is int and type(receipt["runAttempt"]) is int, "release receipt run identity must use integers")

    manifest = read_json(archive.read(files[MANIFEST]))
    require(set(manifest) == {"checksums", "artifacts"}, "incorrect release group manifest fields")
    require(manifest["checksums"] == checksums and isinstance(manifest["artifacts"], list), "incorrect release group checksum declaration")
    entries = {}
    for entry in manifest["artifacts"]:
        require(isinstance(entry, dict), "release manifest artifact must be an object")
        name = entry.get("name")
        require(name in expected and name not in entries, f"unexpected or duplicate package in manifest: {name}")
        platform, arch, *form = name[len(PREFIX) + len(args.version) + 2:].rsplit(".", 1)[0].split("-")
        expected_form = form[0] if form else None
        require((entry.get("version"), entry.get("channel"), entry.get("commit")) == (args.version, args.channel, args.commit), f"incorrect package version, channel or source commit: {name}")
        require((entry.get("os"), entry.get("arch"), entry.get("form")) == (platform, arch, expected_form), f"incorrect package platform, architecture or format: {name}")
        require(type(entry.get("size")) is int and entry["size"] > 0 and entry["size"] == files[name].file_size, f"incorrect package byte length: {name}")
        require(isinstance(entry.get("sha256"), str) and SHA256.fullmatch(entry["sha256"]), f"invalid package SHA-256: {name}")
        if origin.group == "android":
            require(entry.get("signerSha256") == signer, f"incorrect Android signing certificate: {name}")
        entries[name] = dict(entry)
    require(entries.keys() == expected.keys(), "release group manifest does not contain its exact package set")
    require(archive.read(files[checksums]) == sums_text(entries.values()).encode("ascii"), "SHA256SUMS does not exactly match the release group manifest")
    return entries, signer, archive.read(files[ANDROID_VERIFICATION_PATH]) if origin.group == "android" else None, evidence_name


def verify_android_report(data, entries, apk_contents, args, build_number):
    report = read_json(data)
    require(isinstance(report, dict), "Android verification report must be a JSON object")
    report_fields = {
        "source", "tree", "concord", "channel", "tag", "appEnv", "applicationId",
        "versionName", "versionCode", "signerSha256", "buildExitCode", "sourceExitCode",
        "targets", "bundledAssetSha256", "lastDistributedVersionCode",
    }
    if args.channel == "preview":
        report_fields.add("minimumReleaseVersion")
    require(set(report) == report_fields, "Android verification report fields differ from the trusted helper contract")
    require(report.get("appEnv") == ("stable" if args.channel == "stable" else "pre"), "Android build environment does not match the release channel")
    require((report.get("source"), report.get("tree"), report.get("concord")) == (args.commit, args.source_tree, args.concord_sha), "Android verification source identity mismatch")
    app_version = args.build_version.split("+", 1)[0]
    require((report.get("applicationId"), report.get("versionName"), report.get("versionCode")) == (PRODUCTION_APPLICATION_ID, app_version, build_number), "Android verification package identity mismatch")
    require((report.get("signerSha256"), report.get("channel"), report.get("tag")) == (args.expected_android_signer, args.channel, args.release_tag), "Android verification signer, channel or tag mismatch")
    require(report.get("lastDistributedVersionCode") == str(args.last_distributed_version_code), "Android verification prior versionCode mismatch")
    if args.channel == "preview":
        require(report.get("minimumReleaseVersion") == args.minimum_release_version, "Android verification stable version floor mismatch")
    require(type(report.get("buildExitCode")) is int and report["buildExitCode"] == 0 and type(report.get("sourceExitCode")) is int and report["sourceExitCode"] == 0, "Android build or source verifier did not succeed")
    expected_bundled = {"assets/data/GEOSITE.dat", "assets/data/smart-config-kit-concord.js", "assets/data/smart-config-kit-concord.source.json"}
    bundled = report.get("bundledAssetSha256")
    require(isinstance(bundled, dict) and bundled.keys() == expected_bundled, "Android verification bundled asset set differs from the approved three-source allowlist")
    require(all(isinstance(value, str) and SHA256.fullmatch(value) for value in bundled.values()), "invalid bundled asset SHA-256")
    targets = report.get("targets")
    require(isinstance(targets, dict) and set(targets) == {"amd64", "arm64", "armv7"}, "Android verification must contain all three ABI targets")
    by_name = {entry["name"]: entry for entry in entries.values()}
    seen_names = set()
    expected_abis = {"amd64": "x86_64", "arm64": "arm64-v8a", "armv7": "armeabi-v7a"}
    for arch, target in targets.items():
        target_fields = {"abi", "flutterOutput", "verified", "name", "sha256", "nativeLibraries", "bundledAssetSha256"}
        require(isinstance(target, dict) and set(target) == target_fields and target.get("verified") is True, "Android ABI verification did not succeed")
        name = target.get("name")
        require(name in by_name and name not in seen_names, f"unexpected or duplicate Android ABI package: {name}")
        entry = by_name[name]
        require(entry["arch"] == arch, f"Android verification target key disagrees with package architecture: {name}")
        require(target.get("sha256") == entry["sha256"], f"Android verification hash differs from manifest: {name}")
        require(target.get("abi") == expected_abis[entry["arch"]], f"incorrect Android ABI for {name}")
        require(target.get("flutterOutput") == f"app-{expected_abis[entry['arch']]}-release.apk", f"incorrect Flutter output identity: {name}")
        native_libraries = target.get("nativeLibraries")
        require(isinstance(native_libraries, list) and all(isinstance(item, str) for item in native_libraries), f"invalid native library evidence: {name}")
        with zipfile.ZipFile(io.BytesIO(apk_contents[name])) as archive:
            apk_names = archive.namelist()
            require(len(apk_names) == len(set(apk_names)), f"duplicate entries in Android APK: {name}")
            actual_libraries = sorted(path for path in apk_names if path.startswith("lib/"))
        require(native_libraries == actual_libraries, f"Android native library evidence differs from APK contents: {name}")
        pattern = re.compile(rf"lib/{re.escape(expected_abis[entry['arch']])}/([^/]+\.so)")
        library_names = set()
        for path in actual_libraries:
            match = pattern.fullmatch(path)
            require(match is not None, f"unexpected Android native library path: {path}")
            library_names.add(match[1])
        require(REQUIRED_ANDROID_LIBRARIES <= library_names, f"APK is missing required native libraries: {name}")
        require(target.get("bundledAssetSha256") == bundled, f"Android bundled asset evidence differs by ABI: {name}")
        seen_names.add(name)
    require(seen_names == set(by_name), "Android verification targets do not match all manifest APKs")
    return report


def collect_release(args):
    app_version, build_number = stable_version_inputs(args)
    expected = expected_release_assets(args.version, android_only=args.android_only)
    required_groups = set(expected)
    origins = read_origins(read_json(args.artifact_index.read_bytes()), args.commit, args.run_id, args.run_attempt)
    require(origins and {origin.group for origin in origins} >= required_groups, "missing release artifact groups: " + ", ".join(sorted(required_groups - {origin.group for origin in origins})))
    require({origin.group for origin in origins} <= required_groups, "release artifact index contains a channel-mixed or unexpected platform group")
    archive_names = {f"{origin.artifact_id}.zip" for origin in origins}
    require({path.name for path in args.archives.iterdir()} == archive_names, "downloaded archive entry set differs from the active Actions artifact IDs")
    require(not args.out.exists() and not args.out.is_symlink(), f"output already exists: {args.out}")
    checksums = f"{PREFIX}-{args.version}-SHA256SUMS"

    selected = {}
    records = {}
    provenance = {}
    android_report = None
    android_report_document = None
    args.out.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix=".release-stage-", dir=args.out.parent) as temporary:
        stage = Path(temporary) / "verified"
        release_assets = stage / "release-assets"
        verification = stage / "verification"
        release_assets.mkdir(parents=True)
        verification.mkdir()
        for origin in origins:
            if origin.group in selected:
                continue
            archive_path = args.archives / f"{origin.artifact_id}.zip"
            try:
                require(archive_path.is_file() and not archive_path.is_symlink(), "archive is not a regular file")
                with archive_path.open("rb") as stream:
                    require("sha256:" + sha256_stream(stream) == origin.archive_digest, "Actions archive digest mismatch")
                    stream.seek(0)
                    with zipfile.ZipFile(stream) as archive:
                        entries, signer, report, evidence_name = read_release_group(
                            archive, origin, expected[origin.group], checksums, args, build_number,
                        )
                        if origin.group == "android":
                            apk_contents = {name: archive.read(name) for name in entries}
                            android_report_document = verify_android_report(report, entries, apk_contents, args, build_number)
                            android_report = report
                        for name, entry in entries.items():
                            dest = release_assets / name
                            with archive.open(name) as source, dest.open("xb") as target:
                                digest = sha256_stream(source, target)
                            require(digest == entry["sha256"], f"package SHA-256 mismatch: {name}")
                            check_package_type(dest)
                            records[name] = {key: entry[key] for key in PACKAGE_FIELDS if key in entry}
                            if "signerSha256" in entry:
                                records[name]["signerSha256"] = entry["signerSha256"]
                            provenance[name] = {
                                "name": name,
                                "sha256": digest,
                                "artifactId": origin.artifact_id,
                                "artifactName": origin.name,
                                "artifactDigest": origin.archive_digest,
                                "runAttempt": origin.attempt,
                                "group": origin.group,
                            }
                        selected[origin.group] = origin
            except (ValueError, KeyError, TypeError, OSError, zipfile.BadZipFile) as error:
                raise VerificationError(f"{origin.name}: {error}") from error

        require(set(selected) == required_groups, "missing verified release artifact groups")
        require(records.keys() == {name for group in expected.values() for name in group}, "verified package set is incomplete")
        require(len(records) == (3 if args.android_only else 15), "verified release package count is incorrect")
        require(len({entry["sha256"] for entry in records.values()}) == len(records), "same package digest used for more than one target")
        entries = [records[name] for name in sorted(records)]
        sums = sums_text(entries).encode("ascii")
        (release_assets / checksums).write_bytes(sums)
        android_apks = [
            {"abi": entry["arch"], "filename": entry["name"], "sha256": entry["sha256"]}
            for entry in entries if entry["os"] == "android"
        ]
        arm64_apk = next((entry for entry in android_apks if entry["abi"] == "arm64"), None)
        require(arm64_apk is not None and android_report_document is not None, "verified Android release identity is missing")
        build_info = {
            "product": "AEROVE",
            "applicationId": PRODUCTION_APPLICATION_ID,
            "versionName": android_report_document["versionName"],
            "versionCode": int(android_report_document["versionCode"]),
            "androidSignerSha256": args.expected_android_signer,
            "signerSha256": args.expected_android_signer,
            "version": args.version,
            "buildVersion": args.build_version,
            "channel": args.channel,
            "appEnv": "stable" if args.channel == "stable" else "pre",
            "buildMode": "release",
            "abi": "arm64-v8a",
            "abis": ["arm64-v8a", "armeabi-v7a", "x86_64"],
            "tag": args.release_tag,
            "commit": args.commit,
            "source": args.commit,
            "tree": args.source_tree,
            "workflowCommit": args.commit,
            "workflowRun": str(args.run_id),
            "workflowAttempt": str(args.run_attempt),
            "concordSha": args.concord_sha,
            "submodules": {"concord": args.concord_sha},
            "runId": args.run_id,
            "runAttempt": args.run_attempt,
            "lastDistributedVersionCode": args.last_distributed_version_code,
            "apkFilename": arm64_apk["filename"],
            "apkSha256": arm64_apk["sha256"],
            "originalBuildFilename": android_report_document["targets"]["arm64"]["flutterOutput"],
            "androidApks": android_apks,
            "bundledAssets": android_report_document["bundledAssetSha256"],
            "checks": {
                "source": android_report_document["source"] == args.commit,
                "androidBuild": android_report_document["buildExitCode"] == 0,
                "androidSource": android_report_document["sourceExitCode"] == 0,
                "signer": android_report_document["signerSha256"] == args.expected_android_signer,
                "allAbis": len(android_report_document["targets"]) == 3,
                "bundledAssets": True,
            },
        }
        write_json(release_assets / "BUILD_INFO.json", build_info)
        write_json(verification / MANIFEST, {"checksums": checksums, "artifacts": entries})
        write_json(verification / PROVENANCE, {
            **build_info,
            "sourceTree": args.source_tree,
            "concordSha": args.concord_sha,
            "artifacts": [provenance[name] for name in sorted(provenance)],
        })
        if android_report is not None:
            (verification / ANDROID_VERIFICATION).write_bytes(android_report)
        stage.rename(args.out)
    print(f"Verified {len(records)} {args.channel} packages from Actions run {args.run_id}: {args.out}")


def read_origins(index, commit, run_id, current_attempt):
    pages = index if isinstance(index, list) else [index]
    origins = []
    seen_names = set()
    seen_ids = set()
    candidate_prefix = f"aerove-platform-{commit}-{run_id}-"
    for page in pages:
        for item in page["artifacts"]:
            name = item["name"]
            match = ARTIFACT_NAME.fullmatch(name)
            if match is None:
                require(not name.startswith(candidate_prefix), f"invalid candidate artifact name: {name}")
                continue
            head, run, group, attempt = match.groups()
            require((head, int(run)) == (commit, run_id), f"{name}: wrong source commit or run")
            require(item["expired"] is True or item["expired"] is False, f"{name}: missing expiration status")
            if item["expired"]:
                continue
            source = item["workflow_run"]
            require(source["id"] == run_id and source["head_sha"] == commit, f"{name}: Actions source mismatch")
            require(0 < int(attempt) <= current_attempt, f"{name}: unexpected future attempt")
            artifact_id = item["id"]
            require(type(artifact_id) is int and artifact_id > 0, f"{name}: invalid artifact ID")
            digest = item["digest"]
            require(
                isinstance(digest, str) and digest.startswith("sha256:") and SHA256.fullmatch(digest[7:]),
                f"{name}: missing official archive SHA-256",
            )
            require(name not in seen_names and artifact_id not in seen_ids, f"{name}: duplicate artifact name or ID")
            seen_names.add(name)
            seen_ids.add(artifact_id)
            origins.append(Origin(name, artifact_id, digest, group, int(attempt)))
    return sorted(origins, key=lambda origin: origin.attempt, reverse=True)


def sums_text(entries):
    ordered = sorted(entries, key=lambda entry: entry["name"])
    return "".join(f"{entry['sha256']}  {entry['name']}\n" for entry in ordered)


def read_candidate(archive, origin, expected, checksums, version, asset_version, commit, run_id):
    files = {}
    for member in archive.infolist():
        name = member.filename
        kind = stat.S_IFMT(member.external_attr >> 16)
        require(name in (MANIFEST, RECEIPT, checksums) or name in expected, f"unexpected archive member: {name}")
        require(
            name == member.orig_filename and not member.is_dir() and kind in (0, stat.S_IFREG),
            f"not a regular package or receipt: {name}",
        )
        require(not member.flag_bits & 1, f"encrypted archive member: {name}")
        require(name not in files, f"duplicate archive member: {name}")
        files[name] = member
    for key in (MANIFEST, RECEIPT, checksums):
        require(key in files, f"missing archive member: {key}")

    receipt = read_json(archive.read(files[RECEIPT]))
    identity = {
        "commit": commit,
        "runId": run_id,
        "runAttempt": origin.attempt,
        "group": origin.group,
        "version": version,
    }
    signer = None
    if origin.group == "android":
        signer = receipt.get("androidSignerSha256")
        require(isinstance(signer, str) and SHA256.fullmatch(signer), "missing verified Android signer SHA-256")
        identity["androidSignerSha256"] = signer
    require(
        receipt == identity and type(receipt["runId"]) is int and type(receipt["runAttempt"]) is int,
        "candidate receipt differs from the expected run, attempt, version or group",
    )

    manifest = read_json(archive.read(files[MANIFEST]))
    require(manifest["checksums"] == checksums, "incorrect checksums filename in manifest")
    entries = {}
    for entry in manifest["artifacts"]:
        name = entry["name"]
        require(name in expected and name in files, f"unexpected or missing package: {name}")
        require(name not in entries, f"duplicate package in manifest: {name}")
        require(
            all(entry[key] == value for key, value in expected[name].items()),
            f"incorrect package platform, architecture or format: {name}",
        )
        require(
            (entry["version"], entry["channel"], entry["commit"]) == (asset_version, "pre", commit),
            f"incorrect package version, channel or source commit: {name}",
        )
        require(
            type(entry["size"]) is int and entry["size"] > 0 and entry["size"] == files[name].file_size,
            f"incorrect package byte length: {name}",
        )
        if signer is not None:
            require(entry.get("signerSha256", signer) == signer, f"incorrect Android signing certificate: {name}")
        require(isinstance(entry["sha256"], str) and SHA256.fullmatch(entry["sha256"]), f"invalid package SHA-256: {name}")
        entries[name] = {key: entry[key] for key in PACKAGE_FIELDS}
    require(
        entries and files.keys() - {MANIFEST, RECEIPT, checksums} == entries.keys(),
        "archive packages and manifest entries do not match",
    )
    require(
        archive.read(files[checksums]) == sums_text(entries.values()).encode("ascii"),
        "SHA256SUMS does not exactly match the package manifest",
    )
    return entries, signer


def check_package_type(path):
    # The platform jobs check embedded architecture, identity, and signing.
    with path.open("rb") as source:
        header = source.read(64)
        if path.suffix == ".dmg" and path.stat().st_size >= 512:
            source.seek(-512, 2)
            header = source.read(4)
    signatures = {
        ".exe": b"MZ",
        ".deb": b"!<arch>\ndebian-binary",
        ".rpm": b"\xed\xab\xee\xdb",
        ".dmg": b"koly",
    }
    if path.suffix in signatures:
        valid = header.startswith(signatures[path.suffix])
    elif path.suffix == ".AppImage":
        valid = header.startswith(b"\x7fELF") and header[8:11] == b"AI\x02"
    else:
        with zipfile.ZipFile(path) as inner:
            names = {item.filename for item in inner.infolist() if not item.is_dir()}
        if path.suffix == ".apk":
            valid = "AndroidManifest.xml" in names
        else:
            valid = "AndroidManifest.xml" not in names and any(n.rsplit("/", 1)[-1] == "FlClash.exe" for n in names)
    require(valid, f"package content does not match {path.suffix}: {path.name}")


def write_json(path, document):
    path.write_bytes((json.dumps(document, indent=2) + "\n").encode("utf-8"))


def collect(args):
    require(
        re.fullmatch(r"[0-9]+\.[0-9]+\.[0-9]+-pre\.[1-9][0-9]*\+[0-9]+", args.version),
        "expected a pre-release version including its build number",
    )
    require(re.fullmatch(r"[0-9a-f]{40}", args.commit), "expected a full lowercase source commit SHA")
    require(args.run_id > 0 and args.run_attempt > 0, "run ID and attempt must be positive")
    require(not args.out.exists() and not args.out.is_symlink(), f"output already exists: {args.out}")
    asset_version = args.version.replace("+", ".")
    expected = expected_assets(asset_version, android=not args.exclude_android)
    checksums = f"{PREFIX}-{asset_version}-SHA256SUMS"
    origins = read_origins(read_json(args.artifact_index.read_bytes()), args.commit, args.run_id, args.run_attempt)
    if args.exclude_android:
        origins = [origin for origin in origins if origin.group != "android"]
    missing_groups = expected.keys() - {origin.group for origin in origins}
    require(not missing_groups, "missing candidate artifact groups: " + ", ".join(sorted(missing_groups)))
    archive_names = {f"{origin.artifact_id}.zip" for origin in origins}
    require(
        {path.name for path in args.archives.iterdir()} == archive_names,
        "downloaded archive entry set differs from the active Actions artifact IDs",
    )

    records = {}
    provenance = {}
    android_signer = None
    args.out.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix=".candidate-stage-", dir=args.out.parent) as temporary:
        stage = Path(temporary) / "verified"
        stage.mkdir()
        for origin in origins:
            archive_path = args.archives / f"{origin.artifact_id}.zip"
            try:
                require(archive_path.is_file() and not archive_path.is_symlink(), "archive is not a regular file")
                with archive_path.open("rb") as stream:
                    require("sha256:" + sha256_stream(stream) == origin.archive_digest, "Actions archive digest mismatch")
                    stream.seek(0)
                    with zipfile.ZipFile(stream) as archive:
                        entries, signer = read_candidate(
                            archive, origin, expected[origin.group], checksums,
                            args.version, asset_version, args.commit, args.run_id,
                        )
                        if signer is not None:
                            # Keep the three APKs and their signer from a single build attempt.
                            if android_signer is not None or entries.keys() != expected["android"].keys():
                                continue
                            android_signer = signer
                        for name, entry in entries.items():
                            if name in records:
                                continue
                            dest = stage / name
                            with archive.open(name) as source, dest.open("xb") as target:
                                digest = sha256_stream(source, target)
                            require(digest == entry["sha256"], f"package SHA-256 mismatch: {name}")
                            check_package_type(dest)
                            records[name] = entry
                            provenance[name] = {
                                "name": name,
                                "sha256": digest,
                                "artifactId": origin.artifact_id,
                                "artifactName": origin.name,
                                "artifactDigest": origin.archive_digest,
                                "runAttempt": origin.attempt,
                                "group": origin.group,
                            }
            except (ValueError, KeyError, TypeError, OSError, zipfile.BadZipFile) as error:
                raise VerificationError(f"{origin.name}: {error}") from error

        missing = {name for group in expected.values() for name in group} - records.keys()
        require(
            not missing,
            "missing verified packages (Android requires all ABIs in one attempt): " + ", ".join(sorted(missing)),
        )
        entries = [records[name] for name in sorted(records)]
        require(len({entry["sha256"] for entry in entries}) == len(entries), "same package digest used for more than one target")
        (stage / checksums).write_bytes(sums_text(entries).encode("ascii"))
        write_json(stage / MANIFEST, {"checksums": checksums, "artifacts": entries})
        write_json(stage / PROVENANCE, {
            "version": args.version,
            "assetVersion": asset_version,
            "commit": args.commit,
            "runId": args.run_id,
            "runAttempt": args.run_attempt,
            "androidSignerSha256": android_signer,
            "artifacts": [provenance[name] for name in sorted(provenance)],
        })
        stage.rename(args.out)
    print(f"Verified {len(entries)} candidate packages from Actions run {args.run_id}: {args.out}")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--version", required=True)
    parser.add_argument("--channel", choices=("internal-pre", "stable", "preview"), default="internal-pre")
    parser.add_argument("--build-version")
    parser.add_argument("--release-tag")
    parser.add_argument("--expected-android-signer")
    parser.add_argument("--last-distributed-version-code", type=int)
    parser.add_argument("--source-tree")
    parser.add_argument("--concord-sha")
    parser.add_argument("--minimum-release-version", default="0.2.1")
    parser.add_argument("--android-only", action="store_true")
    parser.add_argument("--exclude-android", action="store_true")
    parser.add_argument("--commit", required=True)
    parser.add_argument("--run-id", type=int, required=True)
    parser.add_argument("--run-attempt", type=int, required=True)
    parser.add_argument("--artifact-index", type=Path, required=True, help="REST list artifacts response, optionally paginated")
    parser.add_argument("--archives", type=Path, required=True, help="directory containing the original <artifact-id>.zip files")
    parser.add_argument("--out", type=Path, required=True, help="new directory for the verified package set")
    args = parser.parse_args()
    try:
        if args.channel == "internal-pre":
            require(not args.android_only, "--android-only is reserved for trusted preview collection")
            collect(args)
        else:
            require(not args.exclude_android, "--exclude-android is reserved for internal preview diagnostics")
            require(all((args.build_version, args.release_tag, args.expected_android_signer, args.last_distributed_version_code, args.source_tree, args.concord_sha)), "stable and trusted preview collection require complete version, signer and source identity inputs")
            collect_release(args)
    except (ValueError, KeyError, TypeError, OSError, zipfile.BadZipFile) as error:
        parser.exit(1, f"Candidate verification failed: {error}\n")


if __name__ == "__main__":
    main()
