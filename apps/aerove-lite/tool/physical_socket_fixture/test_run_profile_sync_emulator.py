import json
import unittest

from run_profile_sync_emulator import APP, RECEIPT_KEYS, TEST, failure_stage, verify_target


class EmulatorTargetTest(unittest.TestCase):
    def test_exact_apks_and_boot(self):
        paths = {APP: "/data/app/~~old_abc==/dev.aerove.lite-XYZ==/base.apk",
                 TEST: "/data/app/~~old_xyz==/dev.aerove.lite.platform.test-ABC==/base.apk"}
        digests = {paths[APP]: "a" * 64, paths[TEST]: "b" * 64}
        values = {"ro.kernel.qemu": b"1\n", "sys.boot_completed": b"1\n",
                  "ro.build.version.sdk": b"33\n", "ro.product.cpu.abilist": b"arm64-v8a\n"}
        def call(*args):
            if args[1] == "getprop":
                return values[args[2]]
            if args[1] == "pm":
                return ("package:" + paths[args[3]] + "\n").encode()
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


if __name__ == "__main__":
    unittest.main()
