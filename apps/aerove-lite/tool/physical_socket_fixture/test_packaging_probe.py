"""Check that the packaging probe is fail-closed and cannot echo raw logs."""
import subprocess
import sys
import json
from pathlib import Path
import tempfile
import unittest

from packaging_probe import inspect, plugin_evidence, REQUIRED


class PackagingProbeTest(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.home = Path(self.temp.name)
        self.log = self.home / "log"
        self.flutter = self.home / "flutter"
        self.keep = self.home / "keep"
        self.flutter.write_bytes(b"")
        self.keep.write_bytes(b"")

    def check_phase(self, phase, code=0):
        return inspect(phase, self.log, code, 1, self.home, self.flutter, self.keep)

    def test_exact_graph_tasks_required_once(self):
        lines = [task + b" SKIPPED\n" for task in REQUIRED]
        self.log.write_bytes(b"".join(lines))
        self.assertTrue(self.check_phase("plan")[1])
        self.log.write_bytes(b"".join(lines + lines[-1:]))
        self.assertFalse(self.check_phase("plan")[1])
        self.log.write_bytes(b"".join([lines[0], lines[2], lines[1], *lines[3:]]))
        self.assertFalse(self.check_phase("plan")[1])
        self.log.write_bytes(b"".join(lines[:-1]))
        self.assertFalse(self.check_phase("plan")[1])

    def test_failed_assembly_does_not_disclose_private_lines(self):
        self.log.write_bytes(b"> Task :app:minifyReleaseWithR8 FAILED\n"
                             b"* What went wrong:\nCould not GET https://private.invalid/SECRET\n"
                             b"* Try:\nTOKEN\n")
        self.keep.write_bytes(b"unknown private SECRET\n")
        result, valid = self.check_phase("assembly", 1)
        self.assertFalse(valid)
        self.assertEqual(result["lastKnownGradleTask"], ":app:minifyReleaseWithR8")
        self.assertEqual(result["firstGradleFailure"]["categories"], ["dependency_resolution"])
        self.assertEqual(result["keepRulePhases"], [])
        for secret in ("private.invalid", "SECRET", "TOKEN"):
            self.assertNotIn(secret, json.dumps(result))

    def test_plugin_evidence_exposes_only_pinned_labels(self):
        raw = (
            b"Failed to GET resource. HTTP 429 https://plugins.gradle.org/m2/SECRET\n"
            b"Received status code 403 from https://private.invalid/SECRET\n"
            b"* Where:\nBuild file '/PRIVATE_ROOT/apps/aerove-lite/build-logic/build.gradle.kts' line: 1\n"
            b"* What went wrong:\nPlugin [id: 'org.gradle.kotlin.kotlin-dsl', version: 'PRIVATE_VERSION']"
            b" was not found in any of the following sources:\n* Try:\n"
        )
        result = plugin_evidence(raw)
        self.assertEqual(result, {"pluginId": "org.gradle.kotlin.kotlin-dsl", "buildRole": "lite_build_logic",
                                  "observedRepositoryHttp": [{"repository": "gradle_plugin_portal", "status": 429}]})
        for secret in ("PRIVATE_ROOT", "PRIVATE_VERSION", "SECRET", "private.invalid"):
            self.assertNotIn(secret, json.dumps(result))
        self.assertEqual(plugin_evidence(raw.replace(b"org.gradle.kotlin.kotlin-dsl", b"secret.id"))["pluginId"], "other")

    def test_missing_assembly_evidence_does_not_pass(self):
        self.log.write_bytes(b"BUILD SUCCESSFUL\n")
        result, valid = self.check_phase("assembly")
        self.assertFalse(valid)
        self.assertFalse(result["pairVerified"])
        self.assertFalse(result["releaseAccepted"])



    def test_x86_flag_keeps_graph_gate_and_requires_x86_aot(self):
        args = [str(Path(__file__).with_name("packaging_probe.py")), "", str(self.log), "0", "1",
                str(self.home), str(self.flutter), str(self.keep), "--abi", "x86_64"]

        def invoke(phase, code):
            args[1] = phase
            result = subprocess.run([sys.executable, "-B", *args], check=False, capture_output=True, text=True)
            self.assertEqual(result.returncode, code, result.stderr)
            return json.loads(result.stdout)

        self.log.write_bytes(b"".join(task + b" SKIPPED\n" for task in REQUIRED))
        plan = invoke("plan", 0)
        self.assertEqual(plan["abi"], "x86_64")
        self.assertTrue(plan["requiredAbiTaskOrder"])
        self.assertNotIn("x86_64AotSha256", plan)

        self.log.write_bytes(b"BUILD SUCCESSFUL\n")
        self.flutter.write_bytes(b"flutter_task_started\nflutter_task_completed\n")
        self.keep.write_bytes(b"gradle_python_ok\n")
        aot = self.home / "build/app/intermediates/flutter/release/app.so"
        aot.parent.mkdir(parents=True)
        prefix = b"\x7fELF\x02\x01" + bytes(12)
        aot.write_bytes(prefix + b"\xb7\x00")
        self.assertIsNone(invoke("assembly", 11)["x86_64AotSha256"])
        aot.write_bytes(prefix + b"\x3e\x00")
        report = invoke("assembly", 0)
        self.assertEqual(report["abi"], "x86_64")
        self.assertRegex(report["x86_64AotSha256"], r"^[0-9a-f]{64}$")
        self.assertNotIn("arm64AotSha256", report)
        self.assertFalse(report["deviceValidated"])
        self.assertFalse(report["releaseAccepted"])

if __name__ == "__main__":
    unittest.main()
