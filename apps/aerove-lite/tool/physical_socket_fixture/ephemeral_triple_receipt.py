"""Verify disposable fixture + same-graph app and runner without installing them."""
import argparse
import hashlib
import json
from pathlib import Path
import re
import subprocess
from zipfile import BadZipFile, ZipFile

from ephemeral_pair_receipt import collect
from flutter_only_report import DEFAULT_ABI, ELF_MACHINES, elf64_abi_matches
from verify_apk import CORE_LIBRARY, HELPER_LIBRARIES, valid_elf64_shared_object
from verify_signed_pair import BASELINE_SIGNER, digest, require, signer, tool

PACKAGE = "dev.aerove.fixture.socketowner"
HEX = re.compile(r"[0-9a-f]{64}")
PAIR_DIGESTS = ("appSha256", "runnerSha256", "targetMappingSha256", "keepRulesSha256", "signerSha256")


def fixture_contents(tools, directory):
    apk = directory / "fixture.apk"
    receipt_path = directory / "FIXTURE.json"
    require(apk.is_file() and not apk.is_symlink() and 0 < apk.stat().st_size <= 4 * 1024 * 1024,
            "Invalid disposable fixture APK")
    require(receipt_path.is_file() and not receipt_path.is_symlink() and 0 < receipt_path.stat().st_size <= 4096,
            "Invalid disposable fixture receipt")
    row = json.loads(receipt_path.read_text())
    require(isinstance(row, dict) and row.get("packageName") == PACKAGE
            and row.get("signingIdentity") == "one-use-fixture-only"
            and row.get("deviceValidated") is False and row.get("releaseAccepted") is False,
            "Unexpected fixture receipt")
    require(digest(apk) == row.get("apkSha256"), "Fixture APK bytes differ from receipt")
    cert = signer(tool(tools, "apksigner", "verify", "--verbose", "--print-certs", apk))
    require(cert != BASELINE_SIGNER and cert == row.get("signerSha256"), "Unexpected fixture signer")
    badging = tool(tools, "aapt2", "dump", "badging", apk)
    manifest = tool(tools, "aapt2", "dump", "xmltree", "--file", "AndroidManifest.xml", apk)
    require(re.findall(r"^package: name='([^']+)'", badging, re.M) == [PACKAGE]
            and "launchable-activity:" not in badging
            and re.search(r"android:testOnly\([^)]*\)=true$", manifest, re.M)
            and re.search(r'android:name\([^)]*\)="\.PhysicalSocketService"', manifest)
            and re.findall(r"^\s*E: (\S+)", manifest, re.M)
            == ["manifest", "uses-sdk", "uses-permission", "queries", "package", "application", "service"],
            "Unexpected fixture manifest or package")
    return {"fixtureApkSha256": row["apkSha256"], "fixtureSignerSha256": cert}


def bind(pair, fixture):
    require(all(isinstance(pair.get(k), str) and HEX.fullmatch(pair[k]) for k in PAIR_DIGESTS)
            and pair.get("deviceValidated") is False and pair.get("releaseAccepted") is False,
            "Unexpected disposable pair receipt")
    require(fixture["fixtureSignerSha256"] not in (pair["signerSha256"], BASELINE_SIGNER)
            and pair["signerSha256"] != BASELINE_SIGNER, "Fixture and pair must use independent lab signers")
    require(len({pair["appSha256"], pair["runnerSha256"], fixture["fixtureApkSha256"]}) == 3,
            "The three APK roles must be distinct")
    return dict(pair, **fixture, packagesVerified=3)


def apk_architecture(apk, expected_digest, *, abi=None):
    with apk.open("rb") as source:
        require(hashlib.file_digest(source, "sha256").hexdigest() == expected_digest,
                "APK architecture evidence differs from its verified digest")
        source.seek(0)
        with ZipFile(source) as archive:
            names = archive.namelist()
            require(len(names) == len(set(names)), "Duplicate APK archive entries")
            native = {entry.filename for entry in archive.infolist()
                      if entry.filename.startswith("lib/") and not entry.is_dir()}
            if abi is None:
                require(not native and "classes.dex" in names, "Test APK must contain DEX and no native libraries")
                with archive.open("classes.dex") as dex:
                    require(re.fullmatch(rb"dex\n[0-9]{3}\0", dex.read(8)), "Test APK has invalid DEX")
                return "dex-only"
            required = {f"lib/{abi}/{name}" for name in ("libapp.so", "libflutter.so", CORE_LIBRARY, *HELPER_LIBRARIES)}
            require(required <= native, "App APK is missing selected-ABI Flutter, Meow, or helper libraries")
            native_path = re.compile(rf"lib/{re.escape(abi)}/lib[^/\\]+\.so")
            for name in sorted(native):
                require(native_path.fullmatch(name), "App APK contains a foreign or invalid native path")
                with archive.open(name) as library:
                    require(elf64_abi_matches(library.read(20), abi), "App APK ELF machine differs from selected ABI")
            aot = archive.read(f"lib/{abi}/libapp.so")
            require(valid_elf64_shared_object(aot, ELF_MACHINES[abi]), "App APK has invalid Flutter AOT ELF")
            return abi


def collect_triplet(app_dir, graph, tools, analyzer, fixture_dir, *, abi=DEFAULT_ABI):
    fixture = fixture_contents(tools, fixture_dir)
    pair = collect(app_dir, graph, tools, analyzer)
    result = bind(pair, fixture)
    app = app_dir / "build/app/outputs/apk/release/app-release.apk"
    runner = app_dir / "build/flutter-host/platform-qa/outputs/apk/release/platform-qa-release.apk"
    architecture = dict(
        app=apk_architecture(app, pair["appSha256"], abi=abi),
        runner=apk_architecture(runner, pair["runnerSha256"]),
        fixture=apk_architecture(fixture_dir / "fixture.apk", fixture["fixtureApkSha256"]),
    )
    if abi != DEFAULT_ABI:
        result.update(abi=abi, apkAbi=architecture)
    return result


def main():
    p = argparse.ArgumentParser(description=__doc__)
    for key in ("app-dir", "graph", "tools", "analyzer", "fixture-dir"):
        p.add_argument("--" + key, required=True, type=Path)
    p.add_argument("--abi", choices=ELF_MACHINES, default=DEFAULT_ABI)
    a = p.parse_args()
    try:
        result = collect_triplet(a.app_dir, a.graph, a.tools, a.analyzer, a.fixture_dir, abi=a.abi)
    except (OSError, ValueError, KeyError, BadZipFile, subprocess.SubprocessError):
        p.exit(2, "Three-package offline verification failed. No APK installed or published.\n")
    print(json.dumps(result, sort_keys=True))


if __name__ == "__main__":
    main()
