"""Exercise stock Standard log-filter controls on one pre-provisioned owned AVD."""
import argparse
import hashlib
import json
from pathlib import Path
import re
import shlex
import subprocess
import time
import uuid
import xml.etree.ElementTree as ET


PACKAGE = "com.follow.clash.dev"
ACTIVITY = PACKAGE + "/com.follow.clash.MainActivity"
OBSERVER = "dev.aerove.qa.standardlogtree/dev.aerove.qa.standardlogtree.SnapshotInstrumentation"
STATEMENT = ("The Software itself does not provide any proxy server, node, subscription, or network access service, "
             "and has no partnership, agency, or guarantee relationship with any provider of such services.")
TOOLS = "Tools"
UI_DUMP_TIMEOUT = 15
UI_DUMP_MAX_BYTES = 1024 * 1024
SESSION_TIMEOUT = 155
SESSION_RECEIPT_MAX_BYTES = 16 * 1024
SESSION_PHASES = (
    "observer-connect", "open-tools", "confirm-tools-route", "open-general", "confirm-general-route",
    "enable-logcat", "verify-logcat-toggle", "return-to-tools", "open-logs", "confirm-logs-route",
    "observe-empty-logs", "initial-filter-sheet", "select-warning", "warning-filter-sheet",
    "select-reset", "reset-filter-sheet", "verify-filter-effect", "complete",
)
SESSION_ACTIONS = ("Tools", "General", "Logcat", "Logs", "Filter", "warning", "Filter", "Reset", "Filter")
SESSION_FAILURES = {
    "observer-unavailable", "observer-error", "display-geometry-unavailable", "touch-geometry-unavailable",
    "logcat-toggle-semantics", "filter-effect-unobserved", "filter-selection", "ui-wait-timeout",
    "missing-control", "ambiguous-control", "unsafe-logcat-bounds", "scroll-area-unavailable",
    "session-deadline", "input-rejected", "hierarchy-limit",
}
EVIDENCE_LABELS = {"Agree", "Restate the statement", "Confirm", "Got it", "Dashboard", TOOLS}


class UiWaitTimeout(TimeoutError):
    pass


class UiDumpIdleTimeout(TimeoutError):
    pass


class ObserverReceiptError(ValueError):
    pass


def observer_phase_prefix(raw):
    if raw is None or len(raw) > SESSION_RECEIPT_MAX_BYTES:
        return []
    phases = []
    pending = None
    sequence_without_toggle_wait = tuple(p for p in SESSION_PHASES if p != "verify-logcat-toggle")
    for line in raw.splitlines():
        if not line.strip():
            continue
        if line.startswith(b"INSTRUMENTATION_STATUS: phase="):
            if pending is not None:
                break
            phase = line.removeprefix(b"INSTRUMENTATION_STATUS: phase=").decode("ascii", errors="replace")
            candidate = tuple(phases + [phase])
            if not (SESSION_PHASES[:len(candidate)] == candidate or sequence_without_toggle_wait[:len(candidate)] == candidate):
                break
            pending = phase
        elif line == b"INSTRUMENTATION_STATUS_CODE: 0" and pending is not None:
            phases.append(pending)
            pending = None
        else:
            break
    return phases


def observer_receipt(raw):
    if len(raw) > SESSION_RECEIPT_MAX_BYTES:
        raise ObserverReceiptError("oversized-receipt")
    phases = observer_phase_prefix(raw)
    fields = {}
    codes = []
    lines = [line for line in raw.splitlines() if line.strip()]
    if not phases or len(lines) < len(phases) * 2 + 2:
        raise ObserverReceiptError("invalid-receipt")
    for line in lines[len(phases) * 2:]:
        if line.startswith(b"INSTRUMENTATION_CODE: "):
            codes.append(line.removeprefix(b"INSTRUMENTATION_CODE: "))
        elif line.startswith(b"INSTRUMENTATION_RESULT: ") and not codes:
            key, separator, value = line.removeprefix(b"INSTRUMENTATION_RESULT: ").partition(b"=")
            if not separator or key in fields:
                raise ObserverReceiptError("invalid-receipt")
            fields[key] = value
        else:
            raise ObserverReceiptError("invalid-receipt")
    required = {b"schema", b"status", b"phase", b"actions", b"hierarchies", b"swipes", b"logcatChecked",
                b"logsOpened", b"warningSelected", b"resetSelected", b"emptyTransition"}
    geometry_fields = {b"logcatBounds", b"logcatTapArea"}
    if (fields.keys() != required and fields.keys() != required | geometry_fields) or fields[b"schema"] != b"2":
        raise ObserverReceiptError("invalid-receipt")
    status = fields[b"status"].decode("ascii", errors="replace")
    if fields[b"phase"] != phases[-1].encode() or (
            (status == "passed" and codes != [b"-1"]) or
            (status != "passed" and (status not in SESSION_FAILURES or codes != [b"0"]))):
        raise ObserverReceiptError("invalid-receipt")
    numeric = [fields[key] for key in (b"hierarchies", b"swipes")]
    if not all(re.fullmatch(rb"(0|[1-9][0-9]{0,3})", item) for item in numeric):
        raise ObserverReceiptError("invalid-counts")
    hierarchies, swipes = map(int, numeric)
    if swipes > 18:
        raise ObserverReceiptError("invalid-counts")
    bool_keys = (b"logcatChecked", b"logsOpened", b"warningSelected", b"resetSelected", b"emptyTransition")
    if any(fields[key] not in (b"true", b"false") for key in bool_keys):
        raise ObserverReceiptError("invalid-proof")
    logcat, logs, warning, reset, empty = (fields[key] == b"true" for key in bool_keys)
    names = fields[b"actions"].decode("ascii", errors="replace")
    actions = () if names == "none" else tuple(names.split(","))
    no_logcat_tap = tuple(action for action in SESSION_ACTIONS if action != "Logcat")
    if not (actions == SESSION_ACTIONS[:len(actions)] or actions == no_logcat_tap[:len(actions)]):
        raise ObserverReceiptError("invalid-actions")
    result = dict(observerStatus=status, observerPhases=phases, observerHierarchyCount=hierarchies, observerSwipes=swipes,
                  logcatEnabledSemantic=logcat, logsRouteObserved=logs, warningSelectionSemanticsObserved=warning,
                  resetSelectionSemanticsObserved=reset, selectedLevelVerified=warning and reset,
                  emptyStateTransitionVerified=empty, filterEffectVerified=(warning and reset) or empty)
    if geometry_fields <= fields.keys():
        row = parse_bounds(fields[b"logcatBounds"].decode("ascii", errors="replace"))
        area_text = fields[b"logcatTapArea"].decode("ascii", errors="replace")
        area = parse_bounds(area_text)
        if row is None or (area is None and area_text != "[0,0][0,0]") or any(
                value > 8192 for rect in (row, area) if rect is not None for value in rect):
            raise ObserverReceiptError("invalid-geometry")
        result["logcatPlacement"] = dict(bounds=row, safeTapArea=area)
    if status == "passed":
        expected_phases = tuple(p for p in SESSION_PHASES if p != "verify-logcat-toggle" or "Logcat" in actions)
        placement = result.get("logcatPlacement", {})
        row = placement.get("bounds")
        area = placement.get("safeTapArea")
        if (tuple(phases) != expected_phases or actions not in (SESSION_ACTIONS, no_logcat_tap) or
                hierarchies == 0 or not logcat or not logs or not result["filterEffectVerified"] or
                row is None or area is None or not (
                    area[0] < (row[0] + row[2]) // 2 < area[2] and area[1] < row[1] < row[3] < area[3])):
            raise ObserverReceiptError("invalid-proof")
    return result, actions


def parse_bounds(text):
    value = re.fullmatch(r"\[([0-9]{1,4}),([0-9]{1,4})\]\[([0-9]{1,4}),([0-9]{1,4})\]", text)
    if value is None:
        return None
    left, top, right, bottom = map(int, value.groups())
    return (left, top, right, bottom) if right > left and bottom > top else None


def bounds(node):
    return parse_bounds(node.get("bounds", ""))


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


def tree_evidence(root):
    observations = {}
    for label in sorted(EVIDENCE_LABELS):
        nodes = [node for node in root.iter("node") if matches(node, label)]
        tap_targets = targets(root, label)
        if nodes:
            observations[label] = dict(matches=len(nodes), tapTargets=len(tap_targets), nodes=[
                dict(enabled=node.get("enabled") == "true", clickable=node.get("clickable") == "true",
                     selected=selected(node), bounds=bounds(node)) for node in nodes[:3]
            ])
    return observations


def owns_window(data, label, component):
    if data is None:
        return None
    row = re.search(rb"(?m)^\s*(?:" + label + rb")\s*[=:]\s*([^\r\n]+)", data)
    if not row or row[1].strip() == b"null":
        return None
    return re.search(rb"(?<!\S)" + re.escape(component) + rb"(?=[\s}/]|$)", row[1]) is not None


def focus_evidence(data):
    displays = list(re.finditer(rb"(?m)^[ \t]*Display: mDisplayId=([0-9]{1,6})(?: \(organized\))?[ \t]*\r?$", data or b""))
    # The stock phone AVD has a single display. The displays dump has no global focus display ID.
    if len(displays) != 1:
        return dict(focusDisplayId=None, packageWindowFocused=None, packageAppFocused=None)
    display = displays[0]
    body = data[display.end():]
    return dict(focusDisplayId=int(display[1]),
                packageWindowFocused=owns_window(body, rb"mCurrentFocus", PACKAGE.encode()),
                packageAppFocused=owns_window(body, rb"mFocusedApp", PACKAGE.encode()))


class Smoke:
    def __init__(self, args):
        self.args = args
        self.deadline = time.monotonic() + 240
        self.stage = "identity"
        self.adb_operation = None
        self.last_tree = None
        self.last_tree_stage = None
        self.dump_directory = None
        self.dump_index = 0
        self.result = dict(schema=1, diagnosticOnly=True, accepted=False, status="started",
                           apkModified=False, vpnRequested=False, syntheticLogsInjected=False,
                           logContentsVerified=False, stockLogsMayBeEmpty=True,
                           screenshotsCaptured=False, uiTreeTransport="guest-file", actions=[])

    def mark(self, stage):
        self.stage = stage
        print("STANDARD-LOGS-QA stage=" + stage, flush=True)

    def adb(self, *parts, check=True, timeout=8, combine_stderr=False, operation=None, deadline=None):
        self.adb_operation = operation or " ".join(parts[:2])
        remaining = (self.deadline if deadline is None else deadline) - time.monotonic()
        if remaining <= 0:
            raise TimeoutError()
        return subprocess.run([self.args.adb, "-s", self.args.serial, *parts],
                              check=check, stdout=subprocess.PIPE,
                              stderr=subprocess.STDOUT if combine_stderr else subprocess.PIPE,
                              timeout=min(timeout, remaining)).stdout

    def tree(self):
        root = self.guest_file_tree()
        self.last_tree = root
        self.last_tree_stage = self.stage
        return root

    def guest_file_tree(self):
        if self.dump_directory is None:
            directory = f"/data/local/tmp/aerove-standard-logs-{uuid.uuid4().hex}"
            self.adb("shell", "-T", "mkdir", "-m", "700", directory, operation="ui-tree-directory")
            self.dump_directory = directory
        self.dump_index += 1
        path = f"{self.dump_directory}/{self.dump_index}.xml"
        # The guest's waitForIdle can take ten seconds before serializing the hierarchy.
        output = self.adb("shell", "-T", "uiautomator", "dump", path, timeout=UI_DUMP_TIMEOUT,
                          combine_stderr=True, operation="ui-tree-dump")
        if b"ERROR: could not get idle state." in output.splitlines():
            raise UiDumpIdleTimeout()
        size = self.adb("shell", "-T", "stat", "-c", "%s", path, check=False, timeout=3,
                        operation="ui-tree-size").strip()
        if not re.fullmatch(rb"[1-9][0-9]{0,6}", size) or int(size) > UI_DUMP_MAX_BYTES:
            raise ValueError("ui-tree")
        raw = self.adb("exec-out", "cat", path, timeout=3, operation="ui-tree-read")
        if len(raw) != int(size):
            raise ValueError("ui-tree")
        root = ET.fromstring(raw)
        if root.tag != "hierarchy":
            raise ValueError("ui-tree")
        return root

    def observe_liveness(self, failure=False):
        deadline = time.monotonic() + (18 if failure else 9)
        if not failure:
            deadline = min(deadline, self.deadline)

        def read(*parts, check=True):
            try:
                return self.adb(*parts, check=check, timeout=3, deadline=deadline)
            except (OSError, subprocess.SubprocessError):
                return None

        row = {}
        if failure:
            state = read("get-state") or b""
            state = state.strip()
            row.update(adbState=state.decode() if state in (b"device", b"offline", b"unauthorized") else "unknown",
                       shellResponded=read("shell", "-T", "true") is not None)
            if not row["shellResponded"]:
                return row
        pids = read("shell", "-T", "pidof", PACKAGE, check=False)
        pids = pids.strip() if pids is not None else None
        row["packagePids"] = ([int(pid) for pid in pids.split()] if pids is not None and
                              (pids == b"" or re.fullmatch(rb"[0-9]{1,10}(?: [0-9]{1,10}){0,7}", pids)) else None)
        activity = read("shell", "-T", "dumpsys", "-t", "2", "activity", "activities")
        window = read("shell", "-T", "dumpsys", "-t", "2", "window", "displays")
        row["mainActivityResumed"] = owns_window(activity, rb"ResumedActivity", ACTIVITY.encode())
        row.update(focus_evidence(window))
        if not failure:
            return row
        events = read("shell", "-T", "logcat", "-b", "events", "-d", "-t", "128", "-v", "brief", "-s", "am_anr:I")
        if events is not None:
            anr = (rb"(?m)^I/am_anr\s*\(\s*\d+\):\s*\[\s*\d+,\s*\d+,\s*" +
                   re.escape(PACKAGE.encode()) + rb"\s*,")
            row["packageAnrInRecentEvents"] = re.search(anr, events) is not None
        return row

    def cleanup_dump_directory(self):
        if self.dump_directory is not None:
            try:
                self.adb("shell", "-T", "rm", "-rf", "--", self.dump_directory, timeout=3,
                         deadline=time.monotonic() + 3)
            except (OSError, subprocess.SubprocessError):
                self.result["uiTreeCleanupFailed"] = True

    def wait(self, predicate, seconds=22):
        deadline = min(self.deadline, time.monotonic() + seconds)
        while time.monotonic() < deadline:
            root = self.tree()
            found = predicate(root)
            if found:
                return root, found
            time.sleep(0.3)
        raise UiWaitTimeout()

    def tap_node(self, node, label):
        left, top, right, bottom = bounds(node)
        self.adb("shell", "input", "tap", str((left + right) // 2), str((top + bottom) // 2))
        self.result["actions"].append(label)

    def tap(self, label):
        _, matches_found = self.wait(lambda tree: targets(tree, label))
        if len(matches_found) != 1:
            raise ValueError("ambiguous-control")
        self.tap_node(matches_found[0], label)

    def run_observer_session(self):
        self.mark("observer-session")
        self.result.update(uiTreeTransport="observer-session", observerApkSha256=self.args.observer_sha256,
                           observerSessionCount=1)
        try:
            output = self.adb("shell", "-T", "am", "instrument", "-w", "-r", OBSERVER,
                              timeout=SESSION_TIMEOUT, operation="ui-observer-session")
        except (subprocess.TimeoutExpired, subprocess.CalledProcessError) as failure:
            self.result["observerPhases"] = observer_phase_prefix(failure.stdout)
            raise
        self.result["observerPhases"] = observer_phase_prefix(output)
        receipt, actions = observer_receipt(output)
        self.result.update(receipt)
        self.result["actions"].extend(actions)
        if receipt["observerStatus"] != "passed":
            raise ObserverReceiptError(receipt["observerStatus"])

    def run(self):
        if self.adb("shell", "getprop", "ro.kernel.qemu").strip() != b"1":
            raise ValueError("emulator-required")
        api = self.adb("shell", "getprop", "ro.build.version.sdk").strip()
        if api != str(self.args.expected_api).encode("ascii"):
            raise ValueError("api-required")
        self.result["apiLevel"] = int(api)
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
            self.adb("shell", "input", "text", shlex.quote(STATEMENT.replace(" ", "%s")),
                     timeout=30, operation="consent-restatement-input")
            self.wait(lambda tree: any(n.get("text") == STATEMENT for n in tree.iter("node")))
            self.adb("shell", "input", "keyevent", "4", operation="consent-keyboard-dismiss")
            self.tap("Confirm")
            self.tap("Got it")
            self.result["realConsentCompleted"] = True
        self.wait(lambda tree: bool(targets(tree, TOOLS)))
        self.run_observer_session()
        self.result.update(status="passed", stockFilterInteractionPassed=True,
                           sourceScriptSha256=hashlib.sha256(Path(__file__).read_bytes()).hexdigest())
        self.mark("complete")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--adb", required=True)
    parser.add_argument("--serial", required=True)
    parser.add_argument("--out", required=True, type=Path)
    parser.add_argument("--observer-sha256", required=True)
    parser.add_argument("--expected-api", type=int, choices=(33, 35), default=35)
    args = parser.parse_args()
    if not re.fullmatch(r"emulator-[0-9]{4,5}", args.serial):
        parser.error("An owned emulator serial is required")
    if not re.fullmatch(r"[0-9a-f]{64}", args.observer_sha256):
        parser.error("An exact observer APK digest is required")
    args.out.mkdir(parents=True, exist_ok=False)
    smoke = Smoke(args)
    try:
        smoke.run()
    except Exception as failure:
        if isinstance(failure, subprocess.TimeoutExpired):
            kind = "smoke-deadline" if time.monotonic() >= smoke.deadline else "adb-timeout"
        elif isinstance(failure, subprocess.SubprocessError):
            kind = "adb-command"
        elif isinstance(failure, UiDumpIdleTimeout):
            kind = "guest-ui-idle-timeout"
        elif isinstance(failure, UiWaitTimeout):
            kind = "ui-wait-timeout"
        elif isinstance(failure, ObserverReceiptError):
            kind = "ui-observer-receipt"
            smoke.result["observerFailure"] = failure.args[0]
        elif isinstance(failure, TimeoutError):
            kind = "smoke-deadline"
        elif isinstance(failure, ET.ParseError) or (isinstance(failure, ValueError) and failure.args == ("ui-tree",)):
            kind = "ui-tree-unreadable"
        else:
            kind = "ui-or-identity"
        smoke.result.update(status="failed", failureKind=kind, lastAdbOperation=smoke.adb_operation)
        if smoke.last_tree is not None:
            smoke.result["lastGoodTree"] = tree_evidence(smoke.last_tree)
            smoke.result["lastGoodTreeStage"] = smoke.last_tree_stage
        if smoke.stage != "identity":
            smoke.result["failureLiveness"] = smoke.observe_liveness(failure=True)
    finally:
        smoke.cleanup_dump_directory()
    smoke.result["stage"] = smoke.stage
    (args.out / "RESULT.json").write_text(json.dumps(smoke.result, sort_keys=True, indent=2) + "\n", encoding="utf-8")
    print("STANDARD-LOGS-QA status=" + smoke.result["status"], flush=True)
    return 0 if smoke.result["status"] == "passed" else 1


if __name__ == "__main__":
    raise SystemExit(main())
