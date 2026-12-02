"""Exercise stock Standard log-filter controls on one pre-provisioned owned AVD."""
import argparse
import hashlib
import json
from pathlib import Path
import re
import shlex
import subprocess
import time
import xml.etree.ElementTree as ET


PACKAGE = "com.follow.clash.dev"
ACTIVITY = PACKAGE + "/com.follow.clash.MainActivity"
STATEMENT = ("The Software itself does not provide any proxy server, node, subscription, or network access service, "
             "and has no partnership, agency, or guarantee relationship with any provider of such services.")
LEVELS = {"Reset", "debug", "info", "warning", "error", "silent"}


def bounds(node):
    value = re.fullmatch(r"\[(\d+),(\d+)\]\[(\d+),(\d+)\]", node.get("bounds", ""))
    if value is None:
        return None
    left, top, right, bottom = map(int, value.groups())
    return (left, top, right, bottom) if right > left and bottom > top else None


def matches(node, label):
    return node.get("package") == PACKAGE and any(
        label in node.get(key, "").splitlines() for key in ("text", "content-desc"))


def selected(node):
    return node.get("selected") == "true" or node.get("checked") == "true"


def targets(root, label):
    parents = {child: parent for parent in root.iter() for child in parent}
    result = []
    for node in root.iter("node"):
        if not matches(node, label):
            continue
        while node is not None and node.get("package") == PACKAGE:
            if node.get("enabled") == "true" and node.get("clickable") == "true" and bounds(node):
                if node not in result:
                    result.append(node)
                break
            node = parents.get(node)
    return result


class Smoke:
    def __init__(self, args):
        self.args = args
        self.deadline = time.monotonic() + 240
        self.stage = "identity"
        self.result = dict(schema=1, diagnosticOnly=True, accepted=False, status="started",
                           apkModified=False, vpnRequested=False, syntheticLogsInjected=False,
                           logContentsVerified=False, stockLogsMayBeEmpty=True,
                           screenshotsCaptured=False, actions=[])

    def mark(self, stage):
        self.stage = stage
        print("STANDARD-LOGS-QA stage=" + stage, flush=True)

    def adb(self, *parts, check=True, timeout=8):
        if time.monotonic() >= self.deadline:
            raise TimeoutError()
        return subprocess.run([self.args.adb, "-s", self.args.serial, *parts],
                              check=check, capture_output=True, timeout=timeout).stdout

    def tree(self):
        raw = self.adb("exec-out", "uiautomator", "dump", "/dev/tty")
        start = raw.find(b"<hierarchy")
        end = raw.find(b"</hierarchy>", start)
        if start < 0 or end < 0 or len(raw) > 1024 * 1024:
            raise ValueError("ui-tree")
        return ET.fromstring(raw[start:end + len(b"</hierarchy>")])

    def wait(self, predicate, seconds=22):
        deadline = min(self.deadline, time.monotonic() + seconds)
        while time.monotonic() < deadline:
            root = self.tree()
            found = predicate(root)
            if found:
                return root, found
            time.sleep(0.3)
        raise TimeoutError()

    def tap_node(self, node, label):
        left, top, right, bottom = bounds(node)
        self.adb("shell", "input", "tap", str((left + right) // 2), str((top + bottom) // 2))
        self.result["actions"].append(label)

    def control(self, label, scroll=False):
        for _ in range(6 if scroll else 1):
            root = self.tree()
            found = targets(root, label)
            if len(found) == 1:
                return found[0]
            if len(found) > 1:
                raise ValueError("ambiguous-control")
            if not scroll:
                root, found = self.wait(lambda tree: targets(tree, label))
                if len(found) != 1:
                    raise ValueError("ambiguous-control")
                return found[0]
            panes = [n for n in root.iter("node") if n.get("package") == PACKAGE and
                     n.get("scrollable") == "true" and bounds(n)]
            if not panes:
                raise ValueError("scroll-control")
            pane = max(panes, key=lambda n: (bounds(n)[2] - bounds(n)[0]) * (bounds(n)[3] - bounds(n)[1]))
            left, top, right, bottom = bounds(pane)
            x = (left + right) // 2
            self.adb("shell", "input", "swipe", str(x), str(top + (bottom - top) * 4 // 5),
                     str(x), str(top + (bottom - top) // 5), "350")
            time.sleep(0.4)
        raise ValueError("missing-control")

    def tap(self, label, scroll=False):
        self.tap_node(self.control(label, scroll), label)

    def sheet(self):
        def find(root):
            candidates = [node for node in root.iter("node") if
                          all(any(matches(child, label) for child in node.iter("node")) for label in LEVELS)]
            return min(candidates, key=lambda node: len(list(node.iter()))) if candidates else None
        return self.wait(find)[1]

    def sheet_selection(self, sheet, label):
        rows = {level: targets(sheet, level) for level in LEVELS}
        if any(len(value) != 1 for value in rows.values()):
            raise ValueError("ambiguous-filter-sheet")
        known = any(selected(value[0]) for value in rows.values())
        if known and not selected(rows[label][0]):
            raise ValueError("filter-selection")
        return known, rows[label][0]

    def run(self):
        if self.adb("shell", "getprop", "ro.kernel.qemu").strip() != b"1":
            raise ValueError("emulator-required")
        if self.adb("shell", "getprop", "ro.build.version.sdk").strip() != b"35":
            raise ValueError("api-required")
        if b"x86_64" not in self.adb("shell", "getprop", "ro.product.cpu.abilist").strip().split(b","):
            raise ValueError("abi-required")
        if self.adb("shell", "getprop", "sys.boot_completed").strip() != b"1":
            raise ValueError("boot-required")
        paths = self.adb("shell", "pm", "path", PACKAGE).decode().splitlines()
        if len(paths) != 1 or not re.fullmatch(r"package:/data/app/[A-Za-z0-9_./=~+@-]+/base\.apk", paths[0]):
            raise ValueError("installed-package")
        fingerprint = self.adb("shell", "sha256sum", paths[0][8:]).decode().split()[0]
        if not re.fullmatch(r"[a-f0-9]{64}", fingerprint):
            raise ValueError("installed-digest")
        self.result["apkSha256"] = fingerprint
        self.mark("launch")
        launch = self.adb("shell", "am", "start", "-W", "-n", ACTIVITY, timeout=45).decode()
        if not re.search(r"^Status: ok\r?$", launch, re.M):
            raise ValueError("activity-launch")
        duration = re.search(r"^TotalTime: ([0-9]{1,6})\r?$", launch, re.M)
        if duration:
            self.result["activityLaunchTotalTimeMs"] = int(duration.group(1))
        root, _ = self.wait(lambda tree: any(matches(n, "Agree") or matches(n, "Dashboard") for n in tree.iter("node")))
        consent = any(matches(n, "Agree") for n in root.iter("node"))
        self.result["consentPrompted"] = consent
        if consent:
            self.mark("consent")
            self.tap("Agree")
            self.wait(lambda tree: any(matches(n, "Restate the statement") for n in tree.iter("node")))
            _, fields = self.wait(lambda tree: [n for n in tree.iter("node") if n.get("package") == PACKAGE and
                                              n.get("class") == "android.widget.EditText" and bounds(n)])
            if len(fields) != 1:
                raise ValueError("consent-field")
            self.tap_node(fields[0], "restatement-field")
            self.adb("shell", "input", "text", shlex.quote(STATEMENT.replace(" ", "%s")))
            self.wait(lambda tree: any(n.get("text") == STATEMENT for n in tree.iter("node")))
            self.adb("shell", "input", "keyevent", "4")
            self.tap("Confirm")
            self.tap("Got it")
            self.result["realConsentCompleted"] = True
        self.wait(lambda tree: bool(targets(tree, "Tools")))
        self.mark("enable-logcat")
        self.tap("Tools")
        self.tap("General", scroll=True)
        row = self.control("Logcat", scroll=True)
        controls = [n for n in row.iter("node") if n.get("checkable") == "true"]
        if not controls:
            raise ValueError("logcat-toggle-semantics")
        checked = any(selected(n) for n in controls)
        if not checked:
            self.tap_node(row, "Logcat")
            self.wait(lambda tree: any(n.get("checkable") == "true" and selected(n)
                                      for item in targets(tree, "Logcat") for n in item.iter("node")))
        self.result["logcatEnabledSemantic"] = True
        self.adb("shell", "input", "keyevent", "4")
        self.tap("Tools")
        self.tap("Logs", scroll=True)
        self.mark("filter-warning")
        self.tap("Filter")
        sheet = self.sheet()
        self.sheet_selection(sheet, "Reset")
        warning = targets(sheet, "warning")
        if len(warning) != 1:
            raise ValueError("warning-control")
        self.tap_node(warning[0], "warning")
        self.tap("Filter")
        sheet = self.sheet()
        supported, _ = self.sheet_selection(sheet, "warning")
        self.result["warningSelectionSemanticsObserved"] = supported
        self.mark("filter-reset")
        reset = targets(sheet, "Reset")
        if len(reset) != 1:
            raise ValueError("reset-control")
        self.tap_node(reset[0], "Reset")
        self.tap("Filter")
        supported, _ = self.sheet_selection(self.sheet(), "Reset")
        self.result["resetSelectionSemanticsObserved"] = supported
        self.adb("shell", "input", "keyevent", "4")
        self.result.update(status="passed", stockFilterInteractionPassed=True,
                           selectedLevelVerified=bool(self.result["warningSelectionSemanticsObserved"] and supported),
                           sourceScriptSha256=hashlib.sha256(Path(__file__).read_bytes()).hexdigest())
        self.mark("complete")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--adb", required=True)
    parser.add_argument("--serial", required=True)
    parser.add_argument("--out", required=True, type=Path)
    args = parser.parse_args()
    if not re.fullmatch(r"emulator-[0-9]{4,5}", args.serial):
        parser.error("An owned emulator serial is required")
    args.out.mkdir(parents=True, exist_ok=False)
    smoke = Smoke(args)
    try:
        smoke.run()
    except Exception as failure:
        smoke.result.update(status="failed", stage=smoke.stage,
                            failureKind="timeout" if isinstance(failure, (TimeoutError, subprocess.TimeoutExpired)) else
                            "adb-command" if isinstance(failure, subprocess.SubprocessError) else "ui-or-identity")
    smoke.result["stage"] = smoke.stage
    (args.out / "RESULT.json").write_text(json.dumps(smoke.result, sort_keys=True, indent=2) + "\n", encoding="utf-8")
    print("STANDARD-LOGS-QA status=" + smoke.result["status"], flush=True)
    return 0 if smoke.result["status"] == "passed" else 1


if __name__ == "__main__":
    raise SystemExit(main())
