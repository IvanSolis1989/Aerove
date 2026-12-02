"""Exercise stock Standard log-filter controls on one pre-provisioned owned AVD."""
import argparse
import base64
import binascii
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
LEVELS = {"Reset", "debug", "info", "warning", "error", "silent"}
LOGS_TITLE = "Logs"
EXPORT_LOGS = "Export logs"
EMPTY_LOGS = "No Logs yet"
NO_MATCHING_LOGS = "No matching results"
FILTER = "Filter"
TOOLS = "Tools"
GENERAL = "General"
LOGCAT = "Logcat"
UI_DUMP_TIMEOUT = 15
UI_DUMP_MAX_BYTES = 1024 * 1024
OBSERVER_XML_MAX_BYTES = 256 * 1024
OBSERVER_MAX_NODES = 512
EVIDENCE_LABELS = {LOGS_TITLE, EXPORT_LOGS, EMPTY_LOGS, NO_MATCHING_LOGS, FILTER, TOOLS, GENERAL, LOGCAT, "More", "Resources",
                   "Close", "Back", *LEVELS}
OBSERVER_LABELS = EVIDENCE_LABELS | {"Clear search"}
OBSERVER_FLAGS = {"enabled", "clickable", "checkable", "checked", "selected", "scrollable"}


class UiWaitTimeout(TimeoutError):
    pass


class UiDumpIdleTimeout(TimeoutError):
    pass


class ObserverReceiptError(ValueError):
    pass


def observer_receipt(raw, require_touch_bounds=False):
    if len(raw) > 4 * ((OBSERVER_XML_MAX_BYTES + 2) // 3) + 2048:
        raise ObserverReceiptError("oversized-receipt")
    fields = {}
    codes = []
    for line in raw.splitlines():
        if line.startswith(b"INSTRUMENTATION_CODE: "):
            codes.append(line.removeprefix(b"INSTRUMENTATION_CODE: "))
        elif line.startswith(b"INSTRUMENTATION_RESULT: "):
            key, separator, value = line.removeprefix(b"INSTRUMENTATION_RESULT: ").partition(b"=")
            if not separator or key in fields:
                raise ObserverReceiptError("invalid-receipt")
            fields[key] = value
        elif line.strip():
            raise ObserverReceiptError("invalid-receipt")
    status = fields.get(b"status")
    if fields.get(b"schema") != b"1":
        raise ObserverReceiptError("invalid-receipt")
    if fields.keys() == {b"schema", b"status"}:
        if codes == [b"0"] and status in (b"limit", b"snapshot-error", b"touch-geometry-unavailable"):
            raise ObserverReceiptError(status.decode("ascii"))
        if codes == [b"-1"] and status in (b"empty", b"foreign-window"):
            return status.decode("ascii"), ET.Element("hierarchy")
    expected = {b"schema", b"status", b"package", b"width", b"height", b"nodes", b"tree"}
    if require_touch_bounds:
        expected.add(b"touchBounds")
    if (codes != [b"-1"] or status != b"tree" or fields.get(b"package") != PACKAGE.encode() or
            fields.keys() != expected):
        raise ObserverReceiptError("invalid-receipt")
    measurements = [fields[key] for key in (b"width", b"height", b"nodes")]
    if not all(re.fullmatch(rb"[1-9][0-9]{0,3}", number) for number in measurements):
        raise ObserverReceiptError("invalid-measurements")
    width, height, count = map(int, measurements)
    if width > 8192 or height > 8192 or count > OBSERVER_MAX_NODES:
        raise ObserverReceiptError("invalid-measurements")
    try:
        payload = base64.b64decode(fields[b"tree"], validate=True)
        if len(payload) > OBSERVER_XML_MAX_BYTES:
            raise ObserverReceiptError("oversized-tree")
        if not payload.startswith(b"<hierarchy>"):
            raise ObserverReceiptError("invalid-tree")
        root = ET.fromstring(payload)
    except (binascii.Error, ET.ParseError) as error:
        raise ObserverReceiptError("invalid-tree") from error
    nodes = list(root.iter("node"))
    if (root.tag != "hierarchy" or root.attrib or root.text or len(root) != 1 or
            len(nodes) != count or len(list(root.iter())) != count + 1):
        raise ObserverReceiptError("invalid-tree")
    for node in nodes:
        attributes = node.attrib
        if (attributes.keys() != OBSERVER_FLAGS | {"package", "bounds", "text", "content-desc"} or
                attributes["package"] != PACKAGE or node.text or node.tail or
                any(attributes[flag] not in ("true", "false") for flag in OBSERVER_FLAGS) or
                any(line not in OBSERVER_LABELS for key in ("text", "content-desc")
                    for line in attributes[key].splitlines())):
            raise ObserverReceiptError("invalid-node")
        rect = bounds(node)
        if attributes["bounds"] != "[0,0][0,0]" and (rect is None or rect[2] > width or rect[3] > height):
            raise ObserverReceiptError("invalid-node-bounds")
    if require_touch_bounds:
        text = fields[b"touchBounds"].decode("ascii", errors="replace")
        safe = parse_bounds(text)
        if safe is None or safe[2] > width or safe[3] > height:
            raise ObserverReceiptError("invalid-touch-bounds")
        root.set("touchBounds", text)
        root.set("displayBounds", f"[0,0][{width},{height}]")
    return "tree", root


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


def logs_open(root):
    if not any(matches(node, LOGS_TITLE) and bounds(node) for node in root.iter("node")):
        return False
    return bool(targets(root, EXPORT_LOGS)) or any(
        matches(node, EMPTY_LOGS) and bounds(node) for node in root.iter("node"))


def has_title(root, label):
    return any(matches(node, label) and node.get("clickable") == "false" and bounds(node)
               for node in root.iter("node"))


def logs_empty_state(root):
    if (not has_title(root, LOGS_TITLE) or len(targets(root, FILTER)) != 1 or targets(root, "Reset") or
            targets(root, "Clear search")):
        return None
    labels = {label for label in (EMPTY_LOGS, NO_MATCHING_LOGS) if any(
        matches(node, label) and bounds(node) for node in root.iter("node"))}
    return labels.pop() if len(labels) == 1 else None


def tools_open(root):
    return has_title(root, TOOLS) and any(selected(node) for node in targets(root, TOOLS))


def scroll_bounds(root):
    panes = (bounds(node) for node in root.iter("node") if node.get("package") == PACKAGE and
             node.get("scrollable") == "true")
    return max((pane for pane in panes if pane), default=None,
               key=lambda pane: (pane[2] - pane[0]) * (pane[3] - pane[1]))


def logcat_tap_area(root, pane):
    display_area = parse_bounds(root.get("touchBounds", ""))
    if display_area is None or pane is None:
        return None
    left, top, right, bottom = (max(display_area[0], pane[0]), max(display_area[1], pane[1]),
                                min(display_area[2], pane[2]), min(display_area[3], pane[3]))
    return (left, top, right, bottom) if right > left and bottom > top else None


def logcat_row_safe(row_bounds, pane, area):
    if row_bounds is None or pane is None or area is None:
        return False
    left, top, right, bottom = row_bounds
    center = (left + right) // 2
    return (pane[0] <= left < right <= pane[2] and area[0] < center < area[2] and
            area[1] < top < bottom < area[3])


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


def logcat_switches(rows):
    return {node for row in rows for node in row.iter("node")
            if node.get("package") == PACKAGE and node.get("checkable") == "true"}


def logcat_evidence(root):
    nodes = [node for node in root.iter("node") if node.get("package") == PACKAGE]
    rows = targets(root, LOGCAT)
    controls = logcat_switches(rows)
    return dict(packageNodes=len(nodes), labelMatches=sum(matches(node, LOGCAT) for node in nodes),
                tapTargets=len(rows), checkableControls=len(controls), checkedControls=sum(map(selected, controls)))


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
        self.logcat_pre_tap_tree = None
        self.dump_directory = None
        self.dump_index = 0
        self.result = dict(schema=1, diagnosticOnly=True, accepted=False, status="started",
                           apkModified=False, vpnRequested=False, syntheticLogsInjected=False,
                           logContentsVerified=False, stockLogsMayBeEmpty=True,
                           screenshotsCaptured=False, uiTreeTransport="guest-file", actions=[], scrolls=[])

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
        if self.result["uiTreeTransport"] == "observer":
            measure_touch = self.stage == "enable-logcat"
            extras = ("-e", "geometry", "logcat") if measure_touch else ()
            raw = self.adb("shell", "-T", "am", "instrument", "-w", "-r", *extras, OBSERVER,
                           timeout=UI_DUMP_TIMEOUT, operation="ui-observer-snapshot")
            status, root = observer_receipt(raw, require_touch_bounds=measure_touch)
            self.result["lastObserverStatus"] = status
            if status == "tree":
                self.result["observerHierarchyCount"] += 1
        else:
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
            tools_probe = self.result.get("toolsPreDumpShell") if self.stage == "probe-tools-shell" else None
            shell_responded = (tools_probe == "responded" if tools_probe is not None else
                               read("shell", "-T", "true") is not None)
            row.update(adbState=state.decode() if state in (b"device", b"offline", b"unauthorized") else "unknown",
                       shellResponded=shell_responded)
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

    def control(self, label, toward=None):
        def ready(root):
            found = targets(root, label)
            if label == LOGCAT:
                scroll_pane = scroll_bounds(root)
                pane = logcat_tap_area(root, scroll_pane)
                if len(found) == 1:
                    rect = bounds(found[0])
                    safe = logcat_row_safe(rect, scroll_pane, pane)
                    self.result["logcatPlacement"] = dict(bounds=rect, safeTapArea=pane, safe=safe,
                                                          displayBounds=parse_bounds(root.get("displayBounds", "")))
                    if not safe:
                        found = []
            else:
                pane = scroll_bounds(root) if toward and not found else None
            return (found, pane) if found or pane else None

        max_swipes = 6 if toward else 0
        for attempt in range(max_swipes + 1):
            _, (found, pane) = self.wait(ready)
            if len(found) == 1:
                return found[0]
            if len(found) > 1:
                raise ValueError("ambiguous-control")
            if attempt == max_swipes:
                break
            left, top, right, bottom = pane
            x = (left + right) // 2
            upper = top + (bottom - top) // 5
            lower = top + (bottom - top) * 4 // 5
            start, end = (upper, lower) if toward == "start" else (lower, upper)
            self.adb("shell", "input", "swipe", str(x), str(start), str(x), str(end), "350")
            self.result["scrolls"].append(dict(control=label, toward=toward))
            time.sleep(0.4)
        if label == LOGCAT and "logcatPlacement" in self.result:
            raise ValueError("unsafe-logcat-bounds")
        raise ValueError("missing-control")

    def tap(self, label, toward=None):
        self.tap_node(self.control(label, toward), label)

    def probe_tools_shell(self):
        self.mark("probe-tools-shell")
        try:
            self.adb("shell", "-T", "true", timeout=3, operation="tools-pre-dump-shell")
        except subprocess.TimeoutExpired:
            self.result["toolsPreDumpShell"] = "timeout"
            raise
        except subprocess.CalledProcessError as failure:
            self.result["toolsPreDumpShell"] = "nonzero-exit"
            self.result["toolsPreDumpShellExit"] = failure.returncode
            raise
        self.result["toolsPreDumpShell"] = "responded"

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
        selections = [level for level, value in rows.items() if selected(value[0])]
        if selections and selections != [label]:
            raise ValueError("filter-selection")
        return bool(selections), rows[label][0]

    def observe_empty_state(self, label, initial_tree=None):
        if initial_tree is not None and logs_empty_state(initial_tree) == label:
            return True
        try:
            self.wait(lambda tree: logs_empty_state(tree) == label, seconds=6)
        except UiWaitTimeout:
            return False
        return True

    def open_filter(self, phase):
        self.mark(f"find-filter-{phase}")
        node = self.control(FILTER)
        self.mark(f"tap-filter-{phase}")
        self.tap_node(node, FILTER)
        self.mark(f"wait-filter-sheet-{phase}")
        return self.sheet()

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
        self.wait(lambda tree: bool(targets(tree, TOOLS)))
        self.mark("open-tools")
        self.tap(TOOLS)
        self.probe_tools_shell()
        self.result.update(uiTreeTransport="observer", observerApkSha256=self.args.observer_sha256,
                           observerHierarchyCount=0)
        self.mark("confirm-tools-route")
        self.wait(tools_open)
        self.mark("open-general")
        self.tap(GENERAL, toward="end")
        self.mark("confirm-general-route")
        self.wait(lambda tree: has_title(tree, GENERAL) and not targets(tree, GENERAL))
        self.mark("enable-logcat")
        before_liveness = self.observe_liveness()
        row = self.control(LOGCAT, toward="end")
        controls = logcat_switches([row])
        if not controls:
            raise ValueError("logcat-toggle-semantics")
        checked = any(selected(n) for n in controls)
        if not checked:
            self.logcat_pre_tap_tree = self.last_tree
            self.result["logcatTap"] = dict(bounds=bounds(row), beforeTree=logcat_evidence(self.last_tree),
                                            beforeLiveness=before_liveness)
            self.tap_node(row, LOGCAT)
            self.mark("verify-logcat-toggle")
            checked_tree, _ = self.wait(lambda tree: any(map(selected, logcat_switches(targets(tree, LOGCAT)))))
            self.result["logcatTap"]["afterTree"] = logcat_evidence(checked_tree)
        self.result["logcatEnabledSemantic"] = True
        self.mark("return-to-tools")
        self.adb("shell", "input", "keyevent", "4")
        self.wait(tools_open)
        self.mark("open-logs")
        self.tap(LOGS_TITLE, toward="start")
        self.mark("confirm-logs-route")
        initial_tree, _ = self.wait(logs_open)
        self.result["logsRouteObserved"] = True
        self.mark("observe-empty-logs")
        empty_at_baseline = self.observe_empty_state(EMPTY_LOGS, initial_tree)
        self.result["emptyLogsAtBaseline"] = empty_at_baseline
        sheet = self.open_filter("initial")
        self.mark("verify-initial-filter")
        self.sheet_selection(sheet, "Reset")
        warning = targets(sheet, "warning")
        if len(warning) != 1:
            raise ValueError("warning-control")
        self.mark("select-warning")
        self.tap_node(warning[0], "warning")
        warning_empty_effect = False
        if empty_at_baseline:
            self.mark("observe-warning-effect")
            warning_empty_effect = self.observe_empty_state(NO_MATCHING_LOGS)
        self.result["warningEmptyEffectObserved"] = warning_empty_effect
        sheet = self.open_filter("warning")
        self.mark("verify-warning")
        supported, _ = self.sheet_selection(sheet, "warning")
        self.result["warningSelectionSemanticsObserved"] = supported
        reset = targets(sheet, "Reset")
        if len(reset) != 1:
            raise ValueError("reset-control")
        self.mark("select-reset")
        self.tap_node(reset[0], "Reset")
        reset_empty_effect = False
        if warning_empty_effect:
            self.mark("observe-reset-effect")
            reset_empty_effect = self.observe_empty_state(EMPTY_LOGS)
        self.result["resetEmptyEffectObserved"] = reset_empty_effect
        sheet = self.open_filter("reset")
        self.mark("verify-reset")
        supported, _ = self.sheet_selection(sheet, "Reset")
        self.result["resetSelectionSemanticsObserved"] = supported
        self.result["selectedLevelVerified"] = bool(self.result["warningSelectionSemanticsObserved"] and supported)
        self.result["emptyStateTransitionVerified"] = warning_empty_effect and reset_empty_effect
        self.mark("verify-filter-effect")
        self.result["filterEffectVerified"] = (self.result["selectedLevelVerified"] or
                                               self.result["emptyStateTransitionVerified"])
        if not self.result["filterEffectVerified"]:
            raise ValueError("filter-effect-unobserved")
        self.adb("shell", "input", "keyevent", "4")
        self.result.update(status="passed", stockFilterInteractionPassed=True,
                           sourceScriptSha256=hashlib.sha256(Path(__file__).read_bytes()).hexdigest())
        self.mark("complete")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--adb", required=True)
    parser.add_argument("--serial", required=True)
    parser.add_argument("--out", required=True, type=Path)
    parser.add_argument("--observer-sha256", required=True)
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
        if isinstance(failure, ValueError) and failure.args in (
                ("ambiguous-control",), ("missing-control",), ("unsafe-logcat-bounds",),
                ("filter-selection",), ("filter-effect-unobserved",)):
            smoke.result["controlFailure"] = failure.args[0]
        if smoke.last_tree is not None:
            smoke.result["lastGoodTree"] = tree_evidence(smoke.last_tree)
            smoke.result["lastGoodTreeStage"] = smoke.last_tree_stage
        if smoke.stage != "identity":
            smoke.result["failureLiveness"] = smoke.observe_liveness(failure=True)
        if smoke.stage in ("enable-logcat", "verify-logcat-toggle") and smoke.last_tree is not None:
            smoke.result["logcatFailureTree"] = logcat_evidence(smoke.last_tree)
            if smoke.logcat_pre_tap_tree is not None:
                smoke.result["logcatFailureTree"]["readAfterTap"] = (
                    LOGCAT in smoke.result["actions"] and smoke.last_tree is not smoke.logcat_pre_tap_tree)
    finally:
        smoke.cleanup_dump_directory()
    smoke.result["stage"] = smoke.stage
    (args.out / "RESULT.json").write_text(json.dumps(smoke.result, sort_keys=True, indent=2) + "\n", encoding="utf-8")
    print("STANDARD-LOGS-QA status=" + smoke.result["status"], flush=True)
    return 0 if smoke.result["status"] == "passed" else 1


if __name__ == "__main__":
    raise SystemExit(main())
