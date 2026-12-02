"""Run the Sync selector on one explicitly owned, pre-provisioned AVD.

Use a clean test install with the real first-run consent completed in-app and
English selected. A clean fixture may exercise the real consent UI with an
explicit flag; this command does not install or change locale.
"""
import argparse
import hashlib
import json
from pathlib import Path
import re
import subprocess
import tempfile
import time
from uuid import uuid4

from profile_sync_host_barrier import advance_from_baseline, verify_completed, verify_process_restart
from profile_sync_loopback import serve_emulator

APP = "dev.aerove.lite"
TEST = APP + ".platform.test"
RUNNER = TEST + "/dev.aerove.lite.platformqa.AcceptanceCheckpointRunner"
SELECTOR = APP + ".FlutterProductionUiTest#profileSyncReplacesRunningProxyGroup"
RESTART_SELECTOR = APP + ".FlutterProductionUiTest#profileSyncPersistsAfterProcessRestart"
RECEIPT_KEYS = ("qaToken", "source", "tree", "apkSha256", "workflow", "runAttempt")
FAILURE_STAGES = {
    "initialization": "initialization-or-consent",
    "actual-functional-network-settings": "network-settings",
    "first-launch": "initialization-or-consent",
    "select-copy-statement": "initialization-or-consent",
    "actual-restatement": "initialization-or-consent",
    "profile-import-form": "import-form",
    "profile-sync-import-profiles": "import-profiles",
    "profile-sync-import-add": "import-add",
    "profile-sync-import-menu": "import-menu",
    "profile-sync-import-link-locate": "import-link-locate",
    "profile-sync-import-link-click": "import-link-click",
    "profile-sync-import-dialog": "import-dialog",
    "profile-sync-import-fields": "import-fields",
    "profile-sync-import-submit": "import-submit",
    "profile-sync-import-result": "import-result",
    "profile-sync-import-dismiss": "import-dismiss",
    "profile-sync-import-db": "import-db",
    "profile-sync-import-db-root": "import-db-root",
    "profile-sync-import-db-path": "import-db-path",
    "profile-sync-import-db-open": "import-db-open",
    "profile-sync-import-db-schema": "import-db-schema",
    "profile-sync-import-db-query": "import-db-query",
    "profile-sync-import-row": "import-row",
    "profile-sync-import-label": "import-label",
    "profile-sync-import-url": "import-url",
    "profile-sync-import-error-sql-owner": "import-error-sql-owner",
    "profile-sync-import-error-sql": "import-error-sql",
    "profile-sync-import-error-native": "import-error-native",
    "profile-sync-import-error-config": "import-error-config",
    "profile-sync-import-error-http": "import-error-http",
    "profile-sync-import-error-dialog": "import-error-dialog",
    "profile-sync-import-file": "import-file",
    "profile-sync-import-digest": "import-digest",
    "profile-sync-import-card": "import-card",
    "profile-sync-outbound-dashboard": "outbound-dashboard",
    "profile-sync-outbound-mode": "outbound-mode",
    "profile-sync-outbound-cycle": "outbound-cycle",
    "profile-sync-outbound-rule": "outbound-rule",
    "profile-sync-menu": "sync-menu",
    "profile-sync-submit": "sync-submit",
    "profile-sync-wait-native": "sync-wait-native",
    "profile-sync-readback": "sync-readback",
    "profile-sync-stop-before-reconnect": "stop-before-reconnect",
    "profile-sync-reconnect-start": "reconnect-start",
    "profile-sync-reconnect-native": "reconnect-native",
    "profile-sync-reconnect-readback": "reconnect-readback",
    "profile-sync-import-select": "import-select",
    "actual-start-vpn": "start-vpn",
    "profile-sync-baseline": "baseline-group",
    "profile-sync-host-switch": "host-subscription-switch",
    "profile-sync-ui": "sync-update",
    "profile-sync-cleanup": "stop-vpn",
    "actual-stop-vpn": "stop-vpn",
    "profile-sync-candidate-stopped": "candidate-stopped",
    "profile-sync-process-restart-receipt": "restart-receipt",
    "profile-sync-process-restart-persisted": "restart-persisted",
    "profile-sync-process-restart-ui": "restart-ui",
    "profile-sync-process-restart-start": "restart-start",
    "profile-sync-process-restart-native": "restart-native",
    "profile-sync-process-restart-readback": "restart-readback",
    "profile-sync-process-restart-cleanup": "restart-cleanup",
    "profile-sync-process-restart-stopped": "restart-stopped",
}


IMPORT_PHASES = {"prepare", "fetch", "decode", "temp-write", "core-validation",
                 "file-staging", "database-commit",
                 "age-check", "projection", "candidate-path", "candidate-encode", "candidate-write", "validator-call",
                 "validator-connection", "validator-dispatch", "validator-reply", "validator-result", "candidate-cleanup", "share-link-conversion"}
IMPORT_KINDS = {"core-bad-argument", "core-method-failed", "core-other",
                "validation-message", "filesystem", "format", "sqlite-physical-owner",
                "sqlite-physical-path", "sqlite-restart-required", "state", "other",
                "core-path", "core-encoding", "core-size", "timeout", "platform", "plugin-missing",
                "type", "unsupported", "unimplemented", "argument", "dart-error"}


def failed_receipt(raw, values):
    if not raw or len(raw) > 512 * 1024:
        return None
    try:
        receipt = json.loads(raw)
    except (ValueError, RecursionError):
        return None
    if not isinstance(receipt, dict) or any(receipt.get(k) != values[k] for k in RECEIPT_KEYS):
        return None
    if receipt.get("scenarioPassed") is not False or receipt.get("status") != "failed":
        return None
    return receipt


def failure_stage(raw, values):
    receipt = failed_receipt(raw, values)
    stage = receipt.get("stage") if receipt is not None else None
    return FAILURE_STAGES.get(stage, "unknown-android-stage") if isinstance(stage, str) else None


def import_fault(raw, values):
    receipt = failed_receipt(raw, values)
    marker = receipt.get("importFailure") if receipt is not None else None
    if not isinstance(marker, str) or len(marker) > 96:
        return None
    phase, _, kind = marker.partition(":")
    return marker if phase in IMPORT_PHASES and kind in IMPORT_KINDS else None


def instrumentation_evidence(raw, token):
    """Summarize only literal am protocol records from this token's bounded log."""
    if not re.fullmatch(r"sync-[0-9a-f]{32}", token):
        return None, None
    checkpoint = None
    outcomes = set()
    for line in raw.decode("utf-8", "replace").splitlines():
        prefix = f"INSTRUMENTATION_STATUS: aeroveSyncProgress={token}:"
        if line.startswith(prefix):
            stage = FAILURE_STAGES.get(line[len(prefix):])
            if stage is not None:
                checkpoint = stage
        elif re.fullmatch(r"INSTRUMENTATION_RESULT: shortMsg=Process crashed\.?", line):
            outcomes.add("process-crashed")
        elif re.fullmatch(r"INSTRUMENTATION_FAILED: [^\r\n]{1,400}", line):
            outcomes.add("instrumentation-rejected")
        elif re.fullmatch(r"INSTRUMENTATION_STATUS_CODE: -[12]", line):
            outcomes.add("test-failed")
        elif re.fullmatch(r"INSTRUMENTATION_CODE: -?\d{1,4}", line):
            outcomes.add("framework-exited")
    # A framework exit line can accompany failure, so prefer the specific signal.
    outcome = next((x for x in ("process-crashed", "instrumentation-rejected",
                              "test-failed", "framework-exited") if x in outcomes), None)
    return checkpoint, outcome


def instrumentation_command(prefix, selector, values):
    command = [*prefix, "shell", "am", "instrument", "-w", "-r", "-e", "class", selector]
    for key, value in values.items():
        command.extend(("-e", key, value))
    return [*command, RUNNER]


def pattern(value, regex):
    if re.fullmatch(regex, value) is None:
        raise ValueError("Invalid emulator test input")
    return value


def boot_id(call):
    return pattern(call("shell", "cat", "/proc/sys/kernel/random/boot_id").decode().strip(),
                   r"[a-f0-9]{8}(?:-[a-f0-9]{4}){3}-[a-f0-9]{12}")


def verify_target(call, app_sha, runner_sha, expected_abi="arm64-v8a"):
    if call("shell", "getprop", "ro.kernel.qemu").strip() != b"1":
        raise RuntimeError("Refusing non-emulator target")
    if call("shell", "getprop", "sys.boot_completed").strip() != b"1":
        raise RuntimeError("Android has not booted")
    sdk = call("shell", "getprop", "ro.build.version.sdk").strip()
    abi = call("shell", "getprop", "ro.product.cpu.abilist").strip().split(b",")
    if not sdk.isdigit() or int(sdk) < 33 or expected_abi.encode() not in abi:
        label = "ARM64" if expected_abi == "arm64-v8a" else "x86_64"
        raise RuntimeError(f"Need an Android 13+ AVD that supports {label} APKs")
    if expected_abi == "x86_64":
        if call("shell", "getprop", "ro.product.cpu.abi").strip() != b"x86_64":
            raise RuntimeError("The x86_64 control requires a native x86_64 guest")
        package_info = call("shell", "dumpsys", "package", APP)
        installed_abis = re.findall(rb"^[ \t]*primaryCpuAbi=([^ \t\r\n]+)[ \t]*\r?$",
                                    package_info, re.M)
        if installed_abis != [b"x86_64"]:
            raise RuntimeError("Installed application is not uniquely bound to native x86_64")
    for package, expected in ((APP, app_sha), (TEST, runner_sha)):
        paths = call("shell", "pm", "path", package).decode().splitlines()
        if len(paths) != 1 or not paths[0].startswith("package:"):
            raise RuntimeError("Expected exactly one pre-provisioned APK per package")
        path = pattern(paths[0][8:], r"/data/app/[A-Za-z0-9_./=~+@-]+/base\.apk")
        actual = call("shell", "sha256sum", path).decode().split()
        if not actual or actual[0] != expected:
            raise RuntimeError("Installed package does not match its approved fingerprint")
    return boot_id(call)


class HostSyncFailure(RuntimeError):
    """Only fixed stages and safe counters may cross the CI logging boundary."""

    def __init__(self, stage, android_phase=None, responses=None, checkpoint=None, terminal=None, app_fault=None):
        super().__init__(stage)
        self.stage = stage
        self.android_phase = android_phase
        self.responses = responses
        self.checkpoint = checkpoint
        self.terminal = terminal
        self.app_fault = app_fault

    def lines(self):
        yield f"Host phase: {self.stage}"
        if self.android_phase:
            yield f"Android phase: {self.android_phase}"
        if self.checkpoint:
            yield f"Android checkpoint: {self.checkpoint}"
        if self.terminal:
            yield f"Instrumentation terminal: {self.terminal}"
        if self.app_fault:
            yield f"App import fault: {self.app_fault}"
        if self.responses is not None:
            baseline, updated = ("yes" if sent else "no" for sent in self.responses)
            yield f"Fixture HTTP receipts: baseline={baseline} updated={updated}"


def run(args):
    evidence = {"stage": "target-identity"}
    try:
        return _run(args, evidence)
    except Exception as cause:
        stage = evidence["stage"]
        responses = None
        android_phase, app_fault = None, None
        state = evidence.get("fixture")
        if state is not None:
            responses = tuple(row["responses"] > 0 for row in state.receipt()["revisions"])
        read_receipt = evidence.get("read_failed_android_phase")
        if read_receipt is not None:
            try:
                android_phase, app_fault = read_receipt()
            except (OSError, subprocess.SubprocessError, RuntimeError, ValueError):
                pass
        checkpoint, terminal = evidence.get("instrumentation", (None, None))
        raise HostSyncFailure(stage, android_phase, responses, checkpoint, terminal, app_fault) from cause


def _run(args, evidence):
    expected_abi = getattr(args, "expected_abi", None) or "arm64-v8a"
    prefix = [str(Path(args.adb).resolve(strict=True)), "-s",
              pattern(args.serial, r"emulator-[0-9]{4,5}")]

    def call(*parts, check=True):
        return subprocess.run([*prefix, *parts], capture_output=True, check=check, timeout=12).stdout

    initial_boot = verify_target(call, args.apk_sha256, args.runner_sha256, expected_abi)
    evidence["stage"] = "fixture-setup"
    token = "sync-" + uuid4().hex
    remote = f"/sdcard/Android/data/{APP}/files/flutter-production-qa/{token}"
    with tempfile.TemporaryDirectory(prefix="aerove-sync-") as temporary, serve_emulator() as (_, url, state):
        evidence["fixture"] = state
        work = Path(temporary)
        before, after = state.receipt()["revisions"]
        values = dict(
            qaToken=token, source=args.source, tree=args.tree, apkSha256=args.apk_sha256,
            workflow=args.workflow, runAttempt=str(args.attempt), profileSyncIsolatedEmulator="true",
            profileLabel=token, profileUrl=url,
            profileSyncFreshConsent="true" if args.fresh_fixture_consent else "false",
            profileSyncBeforeSha256=before["profileSourceSha256"],
            profileSyncAfterSha256=after["profileSourceSha256"],
        )
        verify_restart = getattr(args, "verify_process_restart", False)
        if verify_restart:
            values["profileSyncVerifyProcessRestart"] = "true"

        def read_failed_android_phase():
            if boot_id(call) != initial_boot:
                return None, None
            raw = call("shell", "cat", remote + "/receipt.json", check=False)
            return failure_stage(raw, values), import_fault(raw, values)

        evidence["read_failed_android_phase"] = read_failed_android_phase
        evidence["stage"] = "instrumentation-launch"
        command = instrumentation_command(prefix, SELECTOR, values)
        with (work / "instrument.log").open("w+b") as log:
            with subprocess.Popen(command, stdout=log, stderr=subprocess.STDOUT) as process:
                try:
                    evidence["stage"] = "baseline-marker"
                    deadline = time.monotonic() + (250 if args.fresh_fixture_consent else 175)
                    marker = b""
                    while process.poll() is None and time.monotonic() < deadline:
                        try:
                            marker = call("shell", "cat", remote + "/profile-sync-baseline.json", check=False)
                        except subprocess.TimeoutExpired:
                            # A busy emulator can delay one poll; the absolute deadline still applies.
                            continue
                        if marker:
                            break
                        time.sleep(0.25)
                    if not marker:
                        raise RuntimeError("No verified initial native and UI group before Sync")
                    evidence["stage"] = "baseline-boot-identity"
                    if boot_id(call) != initial_boot:
                        raise RuntimeError("Emulator restarted before Sync")
                    evidence["stage"] = "baseline-proof"
                    ack = work / "ack.json"
                    ack.write_bytes(advance_from_baseline(marker, token, state))
                    evidence["stage"] = "baseline-ack-push"
                    call("push", str(ack), remote + "/profile-sync-advanced.partial")
                    evidence["stage"] = "baseline-ack-publish"
                    call("shell", "mv", remote + "/profile-sync-advanced.partial",
                         remote + "/profile-sync-advanced.json")
                    evidence["stage"] = "instrumentation-wait"
                    exit_code = process.wait(timeout=300)
                    if exit_code != 0:
                        raise RuntimeError("Android instrumentation process failed")
                finally:
                    log.flush()
                    log.seek(max(0, log.seek(0, 2) - 256 * 1024))
                    checkpoint, terminal = instrumentation_evidence(log.read(256 * 1024), token)
                    rc = process.poll()
                    if terminal is None and rc is not None:
                        terminal = "adb-nonzero" if rc else "adb-exited"
                    if terminal is None and evidence["stage"] == "baseline-marker":
                        terminal = "marker-wait-ended"
                    evidence["instrumentation"] = checkpoint, terminal
                    if rc is None:
                        process.kill()
                        process.wait(timeout=5)
            log.seek(0)
            result = log.read(256 * 1024).decode("utf-8", "replace")
        evidence["stage"] = "instrumentation-result"
        if not re.search(r"\bOK \(1 test(?:s)?\)", result) or "FAILURES!!!" in result:
            raise RuntimeError("Android did not report one successful Sync test")
        evidence["stage"] = "final-build-receipt"
        raw = call("shell", "cat", remote + "/receipt.json")
        identity = json.loads(raw)
        for key in ("qaToken", "source", "tree", "apkSha256", "workflow"):
            if identity.get(key) != values[key]:
                raise RuntimeError("Final receipt does not match the installed build and attempt")
        if identity.get("runAttempt") != str(args.attempt):
            raise RuntimeError("Unexpected build attempt in receipt")
        evidence["stage"] = "final-target-identity"
        if verify_target(call, args.apk_sha256, args.runner_sha256, expected_abi) != initial_boot:
            raise RuntimeError("Emulator restarted during Sync")
        evidence["stage"] = "final-sync-proof"
        result = verify_completed(raw, marker, token, state)
        if not verify_restart:
            return result

        evidence["stage"] = "restart-force-stop"
        previous_pid = identity.get("pid")
        if type(previous_pid) is not int or previous_pid <= 0:
            raise RuntimeError("Sync receipt did not identify its original process")
        observed = call("shell", "pidof", APP, check=False).split()
        if observed and observed != [str(previous_pid).encode("ascii")]:
            raise RuntimeError("Device app process differs from the completed Sync receipt")
        call("shell", "am", "force-stop", APP)
        if call("shell", "pidof", APP, check=False).strip() or boot_id(call) != initial_boot:
            raise RuntimeError("Could not prove process exit on the still-owned emulator")

        evidence["stage"] = "restart-instrumentation"
        restart_token = "sync-" + uuid4().hex
        values = dict(values, qaToken=restart_token, previousQaToken=token,
                      previousReceiptSha256=hashlib.sha256(raw).hexdigest(), profileSyncFreshConsent="false")
        remote = f"/sdcard/Android/data/{APP}/files/flutter-production-qa/{restart_token}"
        evidence["instrumentation"] = None, None
        with (work / "instrument-restart.log").open("w+b") as log:
            try:
                restarted = subprocess.run(instrumentation_command(prefix, RESTART_SELECTOR, values),
                                           stdout=log, stderr=subprocess.STDOUT, timeout=215)
            finally:
                log.seek(max(0, log.seek(0, 2) - 256 * 1024))
                restart_log = log.read(256 * 1024)
                evidence["instrumentation"] = instrumentation_evidence(restart_log, restart_token)
        output = restart_log.decode("utf-8", "replace")
        if restarted.returncode != 0 or not re.search(r"\bOK \(1 test(?:s)?\)", output) or "FAILURES!!!" in output:
            raise RuntimeError("Android did not report one successful process recovery test")

        evidence["stage"] = "restart-target-identity"
        if boot_id(call) != initial_boot:
            raise RuntimeError("Emulator restarted during process recovery")
        # The installed APK pair must still match the fingerprints verified before the owned stop.
        if verify_target(call, args.apk_sha256, args.runner_sha256, expected_abi) != initial_boot:
            raise RuntimeError("Installed identity changed during process recovery")
        evidence["stage"] = "restart-proof"
        recovered_raw = call("shell", "cat", remote + "/receipt.json")
        return result | verify_process_restart(raw, recovered_raw, restart_token)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--confirm-owned-avd", action="store_true", required=True)
    parser.add_argument("--fresh-fixture-consent", action="store_true",
                        help="Exercise first-run consent on the disposable clean test install")
    parser.add_argument("--verify-process-restart", action="store_true",
                        help="Force-stop the owned app after Sync and verify its persisted profile on fresh launch")
    parser.add_argument("--expected-abi", choices=("arm64-v8a", "x86_64"),
                        help="Require native guest and installed app ABI for the x86_64 control")
    parser.add_argument("--adb", required=True)
    parser.add_argument("--serial", required=True)
    for name in ("apk-sha256", "runner-sha256"):
        parser.add_argument("--" + name, required=True, type=lambda v: pattern(v, r"[0-9a-f]{64}"))
    for name in ("source", "tree"):
        parser.add_argument("--" + name, required=True, type=lambda v: pattern(v, r"[0-9a-f]{40}"))
    parser.add_argument("--workflow", required=True, type=lambda v: pattern(v, r"[0-9]{1,20}"))
    parser.add_argument("--attempt", required=True, type=int)
    args = parser.parse_args()
    if not 1 <= args.attempt <= 99:
        parser.error("Attempt out of range")
    try:
        print(json.dumps(run(args), sort_keys=True))
    except HostSyncFailure as failure:
        for line in failure.lines():
            print(line)
        parser.exit(1)


if __name__ == "__main__":
    main()
