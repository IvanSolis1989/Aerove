import json
import unittest

from run_profile_sync_emulator import APP, RECEIPT_KEYS, TEST, failure_stage, verify_target


class EmulatorTargetTest(unittest.TestCase):
    def test_exact_apks_and_boot(self):
        paths = {APP: "/data/app/~~old_abc==/dev.aerove.lite-XYZ==/base.apk",
                 TEST: "/data/app/~~old_xyz==/dev.aerove.lite.platform.test-ABC==/base.apk"}
        digests = {paths[APP]: "a" * 64, paths[TEST]: "b" * 64}
        values = {"ro.kernel.qemu": b"1\n", "sys.boot_completed": b"1\n",
                  "ro.build.version.sdk": b"33\n", "ro.product.cpu.abilist": b"arm64-v8a\n",
                  "ro.product.cpu.abi": b"x86_64\n"}
        package_info = b"    primaryCpuAbi=x86_64\n"
        def call(*args):
            if args[1] == "getprop":
                return values[args[2]]
            if args[1] == "pm":
                return ("package:" + paths[args[3]] + "\n").encode()
            if args[1:] == ("dumpsys", "package", APP):
                return package_info
            if args[1] == "sha256sum":
                return (digests[args[2]] + "  " + args[2] + "\n").encode()
            if args[1:3] == ("cat", "/proc/sys/kernel/random/boot_id"):
                return b"c6881f92-b631-405c-a13a-ce5314772000\n"
            self.fail(args)
        self.assertEqual(verify_target(call, "a" * 64, "b" * 64),
                         "c6881f92-b631-405c-a13a-ce5314772000")
        with self.assertRaisesRegex(RuntimeError, "approved fingerprint"):
            verify_target(call, "a" * 64, "c" * 64)
        values["ro.product.cpu.abilist"] = b"x86_64\n"
        self.assertEqual(verify_target(call, "a" * 64, "b" * 64, expected_abi="x86_64"),
                         "c6881f92-b631-405c-a13a-ce5314772000")
        values["ro.product.cpu.abi"] = b"arm64-v8a\n"
        with self.assertRaisesRegex(RuntimeError, "native x86_64 guest"):
            verify_target(call, "a" * 64, "b" * 64, expected_abi="x86_64")
        values["ro.product.cpu.abi"] = b"x86_64\n"
        for package_info in (b"    primaryCpuAbi=arm64-v8a\n", b"    secondaryCpuAbi=x86_64\n",
                             b"    primaryCpuAbi=x86_64\n    primaryCpuAbi=x86_64\n"):
            with self.assertRaisesRegex(RuntimeError, "Installed application"):
                verify_target(call, "a" * 64, "b" * 64, expected_abi="x86_64")
        with self.assertRaisesRegex(RuntimeError, "supports ARM64"):
            verify_target(call, "a" * 64, "b" * 64)
        values["sys.boot_completed"] = b"0\n"
        with self.assertRaisesRegex(RuntimeError, "not booted"):
            verify_target(call, "a" * 64, "b" * 64)
        values["ro.kernel.qemu"] = b"0\n"
        with self.assertRaisesRegex(RuntimeError, "non-emulator"):
            verify_target(call, "a" * 64, "b" * 64)


class FailureStageTest(unittest.TestCase):
    def test_only_fixed_stage_from_exact_failed_receipt(self):
        pins = {key: "owned-" + key for key in RECEIPT_KEYS}
        failed = dict(pins, status="failed", scenarioPassed=False,
                      stage="profile-sync-ui", error="secret debug text")
        def raw(**changes):
            return json.dumps(failed | changes).encode()
        self.assertEqual(failure_stage(raw(), pins), "sync-update")
        for step in ("profiles", "add", "menu", "link-locate", "link-click", "dialog",
                     "fields", "submit", "result", "dismiss", "db", "row", "file", "digest", "card", "select"):
            self.assertEqual(failure_stage(raw(stage=f"profile-sync-import-{step}"), pins), f"import-{step}")
        for step in ("label", "url", "error-sql-owner", "error-sql", "error-native",
                     "error-config", "error-http", "error-dialog"):
            self.assertEqual(failure_stage(raw(stage=f"profile-sync-import-{step}"), pins),
                             f"import-{step}")
        for step in ("root", "path", "open", "schema", "query"):
            self.assertEqual(failure_stage(raw(stage=f"profile-sync-import-db-{step}"), pins),
                             f"import-db-{step}")
        for step in ("menu", "submit", "wait-native", "readback"):
            self.assertEqual(failure_stage(raw(stage=f"profile-sync-{step}"), pins), f"sync-{step}")
        self.assertEqual(failure_stage(raw(stage="profile-sync-outbound-mode"), pins), "outbound-mode")
        self.assertEqual(failure_stage(raw(stage="profile-import-form"), pins), "import-form")
        self.assertEqual(failure_stage(raw(stage="actual-start-vpn"), pins), "start-vpn")
        self.assertEqual(failure_stage(raw(stage="actual-stop-vpn"), pins), "stop-vpn")
        self.assertEqual(failure_stage(raw(stage="profile-sync-host-switch"), pins),
                         "host-subscription-switch")
        self.assertEqual(failure_stage(raw(stage="actual-restatement"), pins),
                         "initialization-or-consent")
        self.assertEqual(failure_stage(raw(stage="secret debug text"), pins),
                         "unknown-android-stage")
        for mismatch in ("qaToken", "source", "tree", "apkSha256", "workflow", "runAttempt"):
            self.assertIsNone(failure_stage(raw(**{mismatch: "another-run"}), pins))
        self.assertIsNone(failure_stage(raw(status="captured", scenarioPassed=True), pins))
        self.assertIsNone(failure_stage(raw(stage=[]), pins))
        self.assertIsNone(failure_stage(b'{"invalid":', pins))
        self.assertIsNone(failure_stage(raw(error="x" * (512 * 1024)), pins))


class ImportFaultEvidenceTest(unittest.TestCase):
    def test_bound_to_pinned_failed_receipt_and_both_allowlists(self):
        from run_profile_sync_emulator import import_fault
        pins = {key: "owned-" + key for key in RECEIPT_KEYS}
        signed = dict(pins, status="failed", scenarioPassed=False,
                      importFailure="database-commit:sqlite-physical-path")
        def read(**changes):
            return import_fault(json.dumps(signed | changes).encode(), pins)
        self.assertEqual(read(), "database-commit:sqlite-physical-path")
        self.assertIsNone(read(qaToken="different-run"))
        self.assertIsNone(read(scenarioPassed=True))
        self.assertIsNone(read(importFailure="fetch:secret-value"))
        self.assertIsNone(read(importFailure="secret-stage:filesystem"))
        self.assertIsNone(read(importFailure="fetch:filesystem:secret"))
        self.assertEqual(read(importFailure="validator-connection:timeout"), "validator-connection:timeout")
        self.assertEqual(read(importFailure="projection:type"), "projection:type")

    def test_overlay_only_accepts_exact_unmodified_sources(self):
        from pathlib import Path
        from tempfile import TemporaryDirectory
        from stage_import_trace import (ACTION, BOOT, CAPABILITIES, CONTROLLER, CORE_ACTION, HOST, MEOW, MODEL, PINS,
                                        SETUP, VPN_DISPATCH_MARKS, prepare)
        repo = Path(__file__).resolve().parents[4]
        with TemporaryDirectory() as room:
            root = Path(room).resolve()
            for path in PINS:
                (root / path).parent.mkdir(parents=True, exist_ok=True)
                # Match the canonical Git bytes used by the pinned Linux fixture.
                (root / path).write_bytes((repo / path).read_bytes().replace(b"\r\n", b"\n"))
            output = prepare(root)
            self.assertEqual(set(output), set(PINS))
            self.assertIn("AEROVE-QA startup consent-accepted", output[BOOT])
            self.assertIn("AEROVE-QA startup connection-ready", output[MEOW])
            self.assertIn("AEROVE-QA startup action-error:", output[CORE_ACTION])
            self.assertIn("AEROVE-QA startup native-capabilities-error:", output[HOST])
            self.assertIn('external fun capabilities(): String\n', output[CAPABILITIES])
            self.assertIn('getDeclaredMethod("capabilities").invoke(null) as String?', output[CAPABILITIES])
            self.assertIn("capability-jni-payload:", output[CAPABILITIES])
            self.assertIn("MeowCapabilitiesCodec.decode(encoded", output[CAPABILITIES])
            self.assertIn("traceImport?.call('candidate-write');", output[CONTROLLER])
            self.assertIn("traceImport?.call('validator-dispatch');", output[MEOW])
            self.assertIn("traceImport?.call('core-validation');", output[MODEL])
            self.assertIn("await _commitPreparedImport", output[ACTION])
            for pattern, kind in (("MessageException()", "message"),
                                  ("PlatformException()", "platform"),
                                  ("MissingPluginException()", "plugin-missing")):
                self.assertIn(f"      {pattern} => '{kind}',", output[SETUP])
                for stage in ("setup-state-threw", "get-profile-threw", "setup-digest-threw"):
                    self.assertIn(f"{stage}-{kind}", VPN_DISPATCH_MARKS)
            self.assertIn("_traceQaSetupFault('setup-digest-threw', e);", output[SETUP])
            self.assertNotIn("aerove-import-", (root / ACTION).read_text())
            (root / ACTION).write_text("mutated")
            with self.assertRaisesRegex(ValueError, "Exact regular application source"):
                prepare(root)


class CheckpointEvidenceTest(unittest.TestCase):
    def test_token_bound_progress_ignores_spoofed_and_unknown_output(self):
        from run_profile_sync_emulator import instrumentation_evidence
        own, other = "sync-" + "1"*32, "sync-" + "2"*32
        raw = "\n".join([
            f"INSTRUMENTATION_STATUS: aeroveSyncProgress={own}:first-launch",
            f"INSTRUMENTATION_STATUS: aeroveSyncProgress={other}:profile-sync-import-card",
            f"INSTRUMENTATION_STATUS: aeroveSyncProgress={own}:profile-sync-import-submit",
            f"INSTRUMENTATION_STATUS: aeroveSyncProgress={own}:raw-secret",
            "INSTRUMENTATION_STATUS_CODE: -2",
            "INSTRUMENTATION_CODE: -1",
        ]).encode()
        self.assertEqual(instrumentation_evidence(raw, own), ("import-submit", "test-failed"))
        self.assertEqual(instrumentation_evidence(raw, "unowned"), (None, None))

    def test_bounds_and_prioritizes_am_protocol_terminals(self):
        from run_profile_sync_emulator import instrumentation_evidence
        token = "sync-" + "1"*32
        self.assertEqual(instrumentation_evidence(b"normal output; Process crashed.", token), (None, None))
        for raw, wanted in (
            (b"INSTRUMENTATION_FAILED: internal failure data", "instrumentation-rejected"),
            (b"INSTRUMENTATION_RESULT: shortMsg=Process crashed.\nINSTRUMENTATION_CODE: 0", "process-crashed"),
            (b"INSTRUMENTATION_CODE: -1", "framework-exited"),
        ):
            self.assertEqual(instrumentation_evidence(raw, token), (None, wanted))


class HostFailureEvidenceTest(unittest.TestCase):
    def test_bad_baseline_marker_reports_only_fixed_phase_and_real_http_receipt(self):
        import subprocess
        from pathlib import Path
        from tempfile import TemporaryDirectory
        from types import SimpleNamespace
        from unittest.mock import patch
        from urllib.request import urlopen

        import run_profile_sync_emulator as runner

        test_values = {}
        boot = "aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee"

        class Instrument:
            def __enter__(self):
                return self

            def __exit__(self, *_exc):
                return False

            def poll(self):
                return getattr(self, "rc", None)

            def kill(self):
                self.rc = -9

            def wait(self, timeout):
                return self.rc

        def start(command, **_kw):
            for index, flag in enumerate(command):
                if flag == "-e":
                    test_values[command[index + 1]] = command[index + 2]
            url = test_values["profileUrl"].replace("10.0.2.2:", "127.0.0.1:")
            with urlopen(url, timeout=3) as response:
                self.assertGreater(len(response.read()), 0)
            return Instrument()

        def adb(command, **_kw):
            if command[-1].endswith("/profile-sync-baseline.json"):
                raw = b'{"raw-secret": "should not be visible"}'
            elif command[-1].endswith("/receipt.json"):
                raw = json.dumps(dict({k: test_values[k] for k in RECEIPT_KEYS},
                                      stage="profile-sync-import-card", status="failed",
                                      scenarioPassed=False, error="raw-secret")).encode()
            else:
                raise AssertionError("Unexpected mock command")
            return subprocess.CompletedProcess(command, 0, stdout=raw)

        with TemporaryDirectory() as folder:
            path = Path(folder) / "adb"
            path.touch()
            args = SimpleNamespace(adb=path, serial="emulator-5554", apk_sha256="a"*64,
                                   runner_sha256="b"*64, source="c"*40, tree="d"*40, workflow="99",
                                   attempt=1, fresh_fixture_consent=True)
            with patch.object(runner, "verify_target", return_value=boot), \
                    patch.object(runner, "boot_id", return_value=boot), \
                    patch.object(runner.subprocess, "Popen", side_effect=start), \
                    patch.object(runner.subprocess, "run", side_effect=adb):
                with self.assertRaises(runner.HostSyncFailure) as failure:
                    runner.run(args)
            self.assertEqual(list(failure.exception.lines()), [
                "Host phase: baseline-proof",
                "Android phase: import-card",
                "Fixture HTTP receipts: baseline=yes updated=no",
            ])

        with patch.object(runner, "_run", side_effect=ValueError("raw-secret")):
            with self.assertRaises(runner.HostSyncFailure) as failure:
                runner.run(None)
        self.assertEqual(list(failure.exception.lines()), ["Host phase: target-identity"])

if __name__ == "__main__":
    unittest.main()
