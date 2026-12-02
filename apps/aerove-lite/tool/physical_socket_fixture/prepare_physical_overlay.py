"""Stage opt-in physical QA source files; never edit the stock tree or build/install."""
import argparse
import hashlib
import os
from pathlib import Path
import shutil
import tempfile

UI = Path("apps/aerove-lite/app/src/androidTest/java/dev/aerove/lite/FlutterProductionUiTest.kt")
RUNNER = Path("apps/aerove-lite/android-platform-qa/src/main/java/dev/aerove/lite/platformqa")
EXACT_UI = "2fc86477eba49a1bbfa1c4d91558ff995e263110ef26ea785defcbcd7f839585"
ANCHOR = "    private fun functionalReceipt(fixture: String) {"
START_VPN = '''    private fun startRealVpn() {
        stage = "actual-start-vpn"
        val permission = android.net.VpnService.prepare(context) != null
        click("Start")
        if (permission) permissionButton("OK")
        requireLabel("Stop")
        awaitCondition("real app-owned Android VPN", 60_000) { ownedVpn().size == 1 }
        capture("actual-vpn-started-${frames.length()}")
    }
'''
START_VPN_WITH_TRACE = '''    private fun startRealVpn(trace: ((String) -> Unit)? = null) {
        stage = "actual-start-vpn"
        trace?.invoke("prepare")
        val permission = android.net.VpnService.prepare(context) != null
        trace?.invoke("control")
        click("Start")
        if (permission) {
            trace?.invoke("consent")
            permissionButton("OK", trace)
        }
        trace?.invoke("stop-label")
        requireLabel("Stop")
        trace?.invoke("owned-network")
        awaitCondition("real app-owned Android VPN", 60_000) { ownedVpn().size == 1 }
        if (permission && trace != null &&
            runCatching { android.net.VpnService.prepare(context) == null }.getOrDefault(false)) {
            trace("consent-granted")
        }
        trace?.invoke("capture")
        capture("actual-vpn-started-${frames.length()}")
        trace?.invoke("complete")
    }
'''
PERMISSION_BUTTON = '''    private fun permissionButton(label: String) {
        val button = awaitNode("real Android VPN permission $label") {
            it.packageName?.toString() == "com.android.vpndialogs" && matches(it, label)
        }
        performClick(button); action("vpn-permission", button, label)
    }
'''
PERMISSION_BUTTON_WITH_TRACE = '''    private fun permissionButton(label: String, trace: ((String) -> Unit)? = null) {
        var rootObserved = false
        val observeRoot: ((AccessibilityNodeInfo?) -> Unit)? = if (trace == null) null else { root ->
            if (!rootObserved && root?.isVisibleToUser == true && root.packageName?.toString() == "com.android.vpndialogs") {
                rootObserved = true
                trace("consent-window")
            }
        }
        val button = awaitNode("real Android VPN permission $label", observeRoot) {
            it.packageName?.toString() == "com.android.vpndialogs" && matches(it, label)
        }
        trace?.invoke("consent-button")
        performClick(button)
        trace?.invoke("consent-clicked")
        action("vpn-permission", button, label)
    }
'''
AWAIT_NODE = '''    private fun awaitNode(reason: String, condition: (AccessibilityNodeInfo) -> Boolean): AccessibilityNodeInfo {
        var result: AccessibilityNodeInfo? = null
        awaitCondition(reason) { result = nodes().firstOrNull { it.isVisibleToUser && condition(it) }; result != null }
        return requireNotNull(result)
    }
'''
AWAIT_NODE_WITH_ROOT_OBSERVER = '''    private fun awaitNode(
        reason: String,
        observeRoot: ((AccessibilityNodeInfo?) -> Unit)? = null,
        condition: (AccessibilityNodeInfo) -> Boolean,
    ): AccessibilityNodeInfo {
        var result: AccessibilityNodeInfo? = null
        awaitCondition(reason) {
            result = nodes(observeRoot).firstOrNull { it.isVisibleToUser && condition(it) }
            result != null
        }
        return requireNotNull(result)
    }
'''
DRIVER = Path(__file__).parent / "driver"
FILES = ("PhysicalSocketDriver.kt", "PhysicalVpnScenario.kt", "ProductionPhysicalVpnBridge.kt", "PhysicalRunEvidence.kt")


def stage(source, out):
    base = (source / UI).read_bytes()
    if hashlib.sha256(base).hexdigest() != EXACT_UI:
        raise ValueError("Exact #373 Flutter UI driver is required; no fuzzy patching")
    if out.exists() or out.is_symlink() or not out.parent.is_dir():
        raise ValueError("Overlay destination must be a new directory under an existing parent")
    body = base.decode("utf-8")
    if body.count(ANCHOR) != 1:
        raise ValueError("Physical UI anchor differs")
    for original, replacement in (
        (START_VPN, START_VPN_WITH_TRACE),
        (PERMISSION_BUTTON, PERMISSION_BUTTON_WITH_TRACE),
        (AWAIT_NODE, AWAIT_NODE_WITH_ROOT_OBSERVER),
        ("    private fun nodes(): List<AccessibilityNodeInfo> {",
         "    private fun nodes(observeRoot: ((AccessibilityNodeInfo?) -> Unit)? = null): List<AccessibilityNodeInfo> {"),
        ("        visit(ui.rootInActiveWindow, 0)",
         "        val root = ui.rootInActiveWindow\n        observeRoot?.invoke(root)\n        visit(root, 0)"),
    ):
        if body.count(original) != 1:
            raise ValueError("Exact VPN tracing helper anchors differ")
        body = body.replace(original, replacement, 1)
    method = (DRIVER / "physical_ui_method.kt.in").read_text()
    if method.count("fun physicalOnlyOrdinaryAppTcp()") != 1:
        raise ValueError("Physical selector missing or repeated")
    scratch = Path(tempfile.mkdtemp(prefix=".physical-overlay-", dir=out.parent))
    try:
        target = scratch / UI
        target.parent.mkdir(parents=True)
        target.write_text(body.replace(ANCHOR, method.rstrip() + "\n\n" + ANCHOR, 1))
        path = scratch / RUNNER
        path.mkdir(parents=True)
        for name in FILES:
            shutil.copyfile(DRIVER / name, path / name)
        os.rename(scratch, out)
    finally:
        if scratch.exists():
            shutil.rmtree(scratch)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--source", type=Path, required=True)
    parser.add_argument("--out", type=Path, required=True)
    args = parser.parse_args()
    try:
        stage(args.source, args.out)
    except (OSError, ValueError) as exc:
        parser.exit(2, f"Could not stage physical-only overlay: {exc}\n")


if __name__ == "__main__":
    main()
