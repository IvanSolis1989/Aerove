"""Static privacy and wire-contract checks for the local usage ledger.

Run from the repository root:

    python tooling/test_usage_ledger_privacy.py

This is not a substitute for Flutter, Android or device tests. It guards the
two properties that are easy to break silently: the ledger stays in its own
local file with no upload path, and it consumes the observation fields that the
Lite host already publishes.
"""

from __future__ import annotations

import json
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
CLIENT = ROOT / "packages" / "aerove_client"
DART = CLIENT / "lib"

USAGE_DART = [
    DART / "models" / "usage.dart",
    DART / "database" / "usage.dart",
    DART / "common" / "usage_sampler.dart",
    DART / "common" / "usage_recorder.dart",
    DART / "providers" / "usage.dart",
    DART / "views" / "usage" / "usage.dart",
    DART / "views" / "usage" / "usage_all.dart",
    DART / "views" / "usage" / "usage_detail.dart",
    DART / "views" / "usage" / "usage_shared.dart",
]

PRIVATE_KEYS = [
    "usageDay",
    "usageWeek",
    "usageMonth",
    "usageAllApps",
    "usageAllDomains",
    "usageAllHosts",
    "usageAllNodes",
    "usageEmptyTitle",
    "usageEmptyDescription",
    "usagePrivacyNote",
    "usageUnknownApp",
    "usageUnknownDomain",
    "usageUnknownHost",
    "usageUnknownNode",
    "usageNode",
    "usageProxy",
    "usageProxyShare",
    "usageShare",
    "usageNoRangeData",
    "usageAllLimitNote",
    "usageRefresh",
    "usageDetails",
    "usageClearHistory",
    "usageClearConfirm",
    "usageCleared",
]


def read(path: Path) -> str:
    return path.read_text(encoding="utf-8")


def check_private_file() -> None:
    path = read(DART / "common" / "path.dart")
    database = read(DART / "database" / "usage.dart")
    backup = read(DART / "common" / "constant.dart")
    assert "'usage.sqlite'" in path or '"usage.sqlite"' in path, "usage file name"
    assert "appPath.usageDatabasePath" in database, "usage DB must use its own path"
    assert "backupDatabaseName = 'database.sqlite'" in backup, "backup stays profile-only"


def check_no_upload() -> None:
    forbidden = [
        "package:dio/",
        "package:http/",
        "package:webdav",
        "Clipboard.",
        "url_launcher",
        "Socket(",
        "HttpClient(",
        "Process.run(",
    ]
    for path in USAGE_DART:
        text = read(path)
        for token in forbidden:
            assert token not in text, f"{path.name} must not use {token}"


def check_lite_observations() -> None:
    telemetry = read(
        ROOT
        / "apps"
        / "aerove-lite"
        / "app"
        / "src"
        / "main"
        / "java"
        / "dev"
        / "aerove"
        / "lite"
        / "flutter"
        / "MeowTelemetryProtocol.kt"
    )
    for kind in ('"request"', '"requestTraffic"', '"requestClosed"'):
        assert kind in telemetry, f"Lite telemetry missing {kind}"
    assert "protocolTracker(data)" in telemetry, "request metadata mapper is required"
    query = read(
        ROOT
        / "apps"
        / "aerove-lite"
        / "app"
        / "src"
        / "main"
        / "java"
        / "dev"
        / "aerove"
        / "lite"
        / "flutter"
        / "MeowQueryProtocol.kt"
    )
    for field in ('"metadata"', '"upload"', '"download"'):
        assert field in query, f"tracker projection missing {field}"


def check_shared_events() -> None:
    event = read(DART / "core" / "event.dart")
    assert "onRequest(" in event, "shared event listener must expose request"
    assert "onRequestTraffic(" in event, "shared event listener must expose traffic"


def check_translations() -> None:
    arb_dir = CLIENT / "arb"
    intl_dir = DART / "l10n" / "intl"
    for arb in sorted(arb_dir.glob("intl_*.arb")):
        tree = json.loads(read(arb))
        for key in PRIVATE_KEYS:
            assert key in tree, f"{arb.name} missing {key}"
        message = intl_dir / (
            "messages_" + arb.stem.removeprefix("intl_") + ".dart"
        )
        text = read(message)
        for key in PRIVATE_KEYS:
            assert f'"{key}"' in text, f"{message.name} missing {key}"
        for key in ("usageProxyShare", "usageShare", "usageAllLimitNote"):
            assert f'"{key}": m' in text, f"{message.name} missing {key} placeholder"


def main() -> int:
    check_private_file()
    check_no_upload()
    check_lite_observations()
    check_shared_events()
    check_translations()
    print("usage ledger privacy/wire static checks passed")
    return 0


if __name__ == "__main__":
    sys.exit(main())
