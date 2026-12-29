#!/usr/bin/env python3
"""Collect verified candidate ZIPs downloaded by ID from one Actions run."""

import argparse
import hashlib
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


def expected_assets(version):
    # Same suffixes as releaseAssetName and the packaging target plans.
    groups = {}
    targets = {
        "android": [("apk", None)],
        "windows": [("exe", "setup"), ("zip", "portable")],
        "macos": [("dmg", None)],
        "linux": [("deb", None), ("AppImage", None), ("rpm", None)],
    }
    for os, types in targets.items():
        arches = ("amd64", "arm64", "armv7") if os == "android" else ("amd64", "arm64")
        for arch in arches:
            group = os if os == "android" else f"{os}-{arch}"
            assets = groups.setdefault(group, {})
            for extension, form in types:
                suffix = f"-{form}" if form else ""
                name = f"{PREFIX}-{version}-{os}-{arch}{suffix}.{extension}"
                assets[name] = {"os": os, "arch": arch, "form": form}
    return groups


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
    expected = expected_assets(asset_version)
    checksums = f"{PREFIX}-{asset_version}-SHA256SUMS"
    origins = read_origins(read_json(args.artifact_index.read_bytes()), args.commit, args.run_id, args.run_attempt)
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
    parser.add_argument("--commit", required=True)
    parser.add_argument("--run-id", type=int, required=True)
    parser.add_argument("--run-attempt", type=int, required=True)
    parser.add_argument("--artifact-index", type=Path, required=True, help="REST list artifacts response, optionally paginated")
    parser.add_argument("--archives", type=Path, required=True, help="directory containing the original <artifact-id>.zip files")
    parser.add_argument("--out", type=Path, required=True, help="new directory for the verified package set")
    args = parser.parse_args()
    try:
        collect(args)
    except (ValueError, KeyError, TypeError, OSError, zipfile.BadZipFile) as error:
        parser.exit(1, f"Candidate verification failed: {error}\n")


if __name__ == "__main__":
    main()
