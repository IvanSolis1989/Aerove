package dev.aerove.qa.standardlogtree;

import android.accessibilityservice.AccessibilityServiceInfo;
import android.app.Activity;
import android.app.Instrumentation;
import android.app.UiAutomation;
import android.content.Context;
import android.graphics.Insets;
import android.graphics.Point;
import android.graphics.Rect;
import android.hardware.display.DisplayManager;
import android.os.Bundle;
import android.os.SystemClock;
import android.text.TextUtils;
import android.view.Display;
import android.view.InputDevice;
import android.view.KeyEvent;
import android.view.MotionEvent;
import android.view.WindowInsets;
import android.view.WindowManager;
import android.view.WindowMetrics;
import android.view.accessibility.AccessibilityNodeInfo;

import java.io.File;
import java.io.FileOutputStream;
import java.io.IOException;
import java.io.OutputStreamWriter;
import java.io.Writer;
import java.nio.charset.StandardCharsets;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.HashSet;
import java.util.List;
import java.util.Set;
import java.util.function.Predicate;

public final class SnapshotInstrumentation extends Instrumentation {
    private static final String APP = "com.follow.clash.dev";
    private static final String AGREE = "Agree";
    private static final String RESTATE = "Restate the statement";
    private static final String CONFIRM = "Confirm";
    private static final String GOT_IT = "Got it";
    private static final String DASHBOARD = "Dashboard";
    private static final String STATEMENT = "The Software itself does not provide any proxy server, node, "
            + "subscription, or network access service, and has no partnership, agency, or guarantee "
            + "relationship with any provider of such services.";
    private static final String TOOLS = "Tools";
    private static final String GENERAL = "General";
    private static final String LOGCAT = "Logcat";
    private static final String LOGS = "Logs";
    private static final String EXPORT = "Export logs";
    private static final String FILTER = "Filter";
    private static final String RESET = "Reset";
    private static final String WARNING = "warning";
    private static final String EMPTY = "No Logs yet";
    private static final String NO_MATCHES = "No matching results";
    private static final String CLEAR_SEARCH = "Clear search";
    private static final List<String> GENERAL_LANDMARKS = Arrays.asList(
            "Startup and background", "Requests and updates", "Inbound", "Connection", "Core",
            "Logs and diagnostics", "Log level", LOGCAT);
    private static final List<String> LEVELS = Arrays.asList(RESET, "debug", "info", WARNING, "error", "silent");
    private static final Set<String> LABELS = new HashSet<>(Arrays.asList(
            AGREE, RESTATE, CONFIRM, GOT_IT, DASHBOARD, TOOLS, GENERAL, LOGCAT, LOGS, EXPORT, FILTER,
            EMPTY, NO_MATCHES, CLEAR_SEARCH));
    private static final int MAX_SCROLL_STEPS = 6;
    private static final int MAX_NODES = 512;
    private static final int MAX_DEPTH = 64;
    private static final long WAIT_MS = 22_000;
    private static final long POST_SCROLL_WAIT_MS = 800;
    private static final long FILTER_ANCHOR_STABLE_MS = 550;
    private static final long FILTER_OPEN_WAIT_MS = 4_000;
    private static final long SESSION_MS = 145_000;

    static {
        LABELS.addAll(LEVELS);
        LABELS.addAll(GENERAL_LANDMARKS);
    }

    private final List<String> actions = new ArrayList<>();
    private final Point displaySize = new Point();
    private Display display;
    private UiAutomation automation;
    private long deadline;
    private String phase = "observer-connect";
    private int hierarchyCount;
    private int swipes;
    private int generalScrollActions;
    private int generalScrollMoves;
    private AccessibilityNodeInfo generalListIdentity;
    private AccessibilityNodeInfo consentField;
    private boolean consentPrompted;
    private boolean restatementVerified;
    private boolean consentCompleted;
    private boolean logcatChecked;
    private boolean logsOpened;
    private boolean warningSelected;
    private boolean resetSelected;
    private boolean emptyTransition;
    private Rect logcatBounds;
    private Rect logcatTapArea;

    @Override
    public void onCreate(Bundle arguments) {
        super.onCreate(arguments);
        start();
    }

    @Override
    public void onStart() {
        deadline = SystemClock.elapsedRealtime() + SESSION_MS;
        try {
            mark("observer-connect");
            automation = getUiAutomation(UiAutomation.FLAG_DONT_SUPPRESS_ACCESSIBILITY_SERVICES);
            if (automation == null) {
                throw new Failure("observer-unavailable");
            }
            AccessibilityServiceInfo info = automation.getServiceInfo();
            info.flags |= AccessibilityServiceInfo.FLAG_INCLUDE_NOT_IMPORTANT_VIEWS;
            automation.setServiceInfo(info);
            DisplayManager displays = getTargetContext().getSystemService(DisplayManager.class);
            display = displays.getDisplay(Display.DEFAULT_DISPLAY);
            display.getRealSize(displaySize);
            if (displaySize.x <= 0 || displaySize.y <= 0 || displaySize.x > 8192 || displaySize.y > 8192) {
                throw new Failure("display-geometry-unavailable");
            }
            exerciseConsent();
            exerciseLogs();
            finish(Activity.RESULT_OK, receipt("passed"));
        } catch (Failure failure) {
            dumpHierarchy("hierarchy.txt", failure.kind);
            finish(Activity.RESULT_CANCELED, receipt(failure.kind));
        } catch (RuntimeException failure) {
            dumpHierarchy("hierarchy.txt", "observer-error");
            finish(Activity.RESULT_CANCELED, receipt("observer-error"));
        }
    }

    private void dumpHierarchy(String name, String status) {
        try {
            File directory = getContext().getExternalFilesDir(null);
            if (directory == null) {
                return;
            }
            directory.mkdirs();
            try (Writer writer = new OutputStreamWriter(
                    new FileOutputStream(new File(directory, name)), StandardCharsets.UTF_8)) {
                writer.write("phase=" + phase + "\nstatus=" + status + "\n");
                writer.write(hierarchyDump("hierarchy.txt".equals(name)
                        && ("open-general".equals(phase) || "open-logs".equals(phase))));
            }
        } catch (IOException | RuntimeException ignored) {
        }
    }

    private String hierarchyDump(boolean refreshToolButtons) {
        AccessibilityNodeInfo root = automation == null ? null : automation.getRootInActiveWindow();
        if (root == null) {
            return "root-unavailable";
        }
        StringBuilder text = new StringBuilder();
        try {
            appendHierarchy(text, root, 0, refreshToolButtons);
        } catch (RuntimeException error) {
            text.append("dump-error: ").append(error.getClass().getSimpleName());
        } finally {
            root.recycle();
        }
        return text.toString();
    }

    private static boolean isUnnamedButton(AccessibilityNodeInfo node) {
        CharSequence owner = node.getPackageName();
        return node.isVisibleToUser() && !node.isClickable() && owner != null && APP.contentEquals(owner)
                && "android.widget.Button".equals(String.valueOf(node.getClassName()))
                && TextUtils.isEmpty(node.getText()) && TextUtils.isEmpty(node.getContentDescription());
    }

    private static void appendHierarchy(
            StringBuilder text, AccessibilityNodeInfo node, int depth, boolean refreshToolButtons) {
        if (depth > 40 || text.length() > 64 * 1024) {
            return;
        }
        boolean refresh = refreshToolButtons && isUnnamedButton(node);
        boolean refreshed = refresh && node.refresh();
        Rect bounds = new Rect();
        node.getBoundsInScreen(bounds);
        int children = node.getChildCount();
        text.append(depth).append(' ')
                .append(node.getClassName()).append(' ')
                .append(bounds.toShortString())
                .append(node.isVisibleToUser() ? " vis" : "")
                .append(node.isScrollable() ? " scroll" : "")
                .append(node.isClickable() ? " click" : "")
                .append(node.isEnabled() ? "" : " disabled")
                .append(refresh ? " refreshed=" + refreshed : "")
                .append(" children=").append(children)
                .append(" text=").append(oneLine(node.getText()))
                .append(" desc=").append(oneLine(node.getContentDescription()))
                .append('\n');
        for (int index = 0; index < children && text.length() <= 64 * 1024; index++) {
            AccessibilityNodeInfo child = refreshed ? node.getChild(index, 0) : node.getChild(index);
            if (child == null) {
                text.append(depth + 1).append(" child-unavailable=").append(index).append('\n');
                continue;
            }
            try {
                appendHierarchy(text, child, depth + 1, refreshToolButtons);
            } finally {
                child.recycle();
            }
        }
    }

    private static String oneLine(CharSequence value) {
        if (value == null) {
            return "";
        }
        String text = value.toString().replace('\n', ' ');
        return text.length() > 120 ? text.substring(0, 120) : text;
    }

    private void exerciseConsent() throws Failure {
        mark("open-consent");
        Item agree = control(AGREE, 0);
        consentPrompted = true;
        tap(agree, AGREE);

        mark("open-restatement");
        await(Page::restatementVisible);
        Page initial = snapshot(true);
        try {
            if (!initial.restatementVisible() || initial.retainedEditor == null) {
                throw new Failure("restatement-field-unavailable");
            }
            consentField = initial.retainedEditor;
            mark("focus-restatement");
            tap(initial.editor, "restatement-field");
            await(Page::restatementActionReady);

            mark("set-restatement");
            Page focused = snapshot(true);
            try {
                if (!focused.restatementActionReady() || focused.retainedEditor == null) {
                    throw new Failure("restatement-field-unavailable");
                }
                Bundle text = new Bundle();
                text.putCharSequence(AccessibilityNodeInfo.ACTION_ARGUMENT_SET_TEXT_CHARSEQUENCE, STATEMENT);
                if (!focused.retainedEditor.performAction(AccessibilityNodeInfo.ACTION_SET_TEXT, text)) {
                    throw new Failure("restatement-action-rejected");
                }
            } finally {
                focused.releaseNodes();
            }

            mark("verify-restatement");
            if (waitFor(Page::restatementReadback, WAIT_MS) == null) {
                throw new Failure("restatement-readback-unverified");
            }
            restatementVerified = true;
            mark("confirm-consent");
            await(Page::confirmationReady);
            Page confirmation = snapshot(true);
            try {
                if (!confirmation.confirmationReady() || confirmation.retainedConfirm == null) {
                    throw new Failure("confirmation-control-unavailable");
                }
                if (!confirmation.retainedConfirm.performAction(AccessibilityNodeInfo.ACTION_CLICK)) {
                    throw new Failure("confirmation-action-rejected");
                }
                actions.add(CONFIRM);
            } finally {
                confirmation.releaseNodes();
            }
        } finally {
            consentField = null;
            initial.releaseNodes();
        }
        mark("dismiss-consent");
        tap(control(GOT_IT, 0), GOT_IT);
        mark("verify-consent-complete");
        await(page -> page.hasTitle(DASHBOARD) && page.targets(TOOLS).size() == 1
                && !page.hasTitle(RESTATE) && !page.hasTitle(GOT_IT) && page.targets(AGREE).isEmpty());
        consentCompleted = true;
    }

    private void exerciseLogs() throws Failure {
        mark("open-tools");
        navigate(TOOLS, 0, Page::toolsOpen, "confirm-tools-route");

        mark("open-general");
        openGeneral();

        mark("enable-logcat");
        Item logcat = findLogcat();
        List<Item> controls = logcat.checkableDescendants();
        if (controls.isEmpty()) {
            throw new Failure("logcat-toggle-semantics");
        }
        if (controls.stream().noneMatch(Item::isSelected)) {
            tap(logcat, LOGCAT);
            mark("verify-logcat-toggle");
            await(page -> page.targets(LOGCAT).stream()
                    .anyMatch(row -> row.checkableDescendants().stream().anyMatch(Item::isSelected)));
        }
        logcatChecked = true;

        mark("return-to-tools");
        back();
        await(Page::toolsOpen);
        mark("open-logs");
        Page initial = navigate(LOGS, -1, Page::logsOpen, "confirm-logs-route");
        logsOpened = true;

        mark("observe-empty-logs");
        boolean emptyBefore = EMPTY.equals(initial.emptyState()) || observeEmpty(EMPTY);
        Item initialSheet = openFilter("initial-filter-sheet");
        selection(initialSheet, RESET);
        mark("select-warning");
        tap(unique(initialSheet.targets(WARNING)), WARNING);
        boolean warningEffect = emptyBefore && observeEmpty(NO_MATCHES);
        Item warningSheet = openFilter("warning-filter-sheet");
        warningSelected = selection(warningSheet, WARNING);
        mark("select-reset");
        tap(unique(warningSheet.targets(RESET)), RESET);
        emptyTransition = warningEffect && observeEmpty(EMPTY);
        Item resetSheet = openFilter("reset-filter-sheet");
        resetSelected = selection(resetSheet, RESET);
        mark("verify-filter-effect");
        if (!(warningSelected && resetSelected) && !emptyTransition) {
            throw new Failure("filter-effect-unobserved");
        }
        back();
        await(page -> page.logsOpen() && page.targets(RESET).isEmpty());
        mark("complete");
    }

    private Page openGeneral() throws Failure {
        dumpHierarchy("tools.txt", "before-general-search");
        for (int attempt = 0; attempt < 3; attempt++) {
            if (waitFor(Page::toolsOpen, 3_000) == null) {
                touchTap(control(TOOLS, 0));
                await(Page::toolsOpen);
            }
            control(GENERAL, 1);
            SystemClock.sleep(500);
            Page settled = snapshot(false, true);
            List<Item> fresh = settled.targets(GENERAL);
            if (fresh.isEmpty() || !settled.toolsOpen()) {
                continue;
            }
            Item item = unique(fresh);
            int navTop = settled.bottomNavTop();
            for (int nudge = 0; nudge < 3 && navTop > 0 && item.bounds.centerY() >= navTop - 24; nudge++) {
                swipe(new Rect(0, 0, displaySize.x, navTop), 1);
                Page moved = snapshot(false, true);
                List<Item> movedItems = moved.targets(GENERAL);
                if (movedItems.isEmpty() || !moved.toolsOpen()) {
                    break;
                }
                item = unique(movedItems);
                navTop = moved.bottomNavTop();
            }
            if (navTop > 0 && item.bounds.centerY() >= navTop - 24) {
                continue;
            }
            dumpHierarchy("tools.txt", "before-general-tap");
            touchTap(item);
            Page general = waitFor(Page::generalSettingsOpen, 8_000);
            if (general != null) {
                actions.add(GENERAL);
                mark("confirm-general-route");
                dumpHierarchy("general.txt", "opened");
                return general;
            }
        }
        throw new Failure("ui-wait-timeout");
    }

    private Item openFilter(String stage) throws Failure {
        mark(stage);
        for (int attempt = 1; attempt <= 2; attempt++) {
            touchTap(awaitSettledFilterControl());
            Page opened = waitFor(page -> page.hasTitle(FILTER) || page.sheet() != null, FILTER_OPEN_WAIT_MS);
            if (opened != null) {
                Item sheet = opened.sheet();
                if (sheet == null) {
                    sheet = await(page -> page.sheet() != null).sheet();
                }
                actions.add(FILTER);
                return sheet;
            }
            dumpHierarchy("filter.txt", "no-filter-sheet-after-tap-" + attempt);
        }
        throw new Failure("ui-wait-timeout");
    }

    private Item awaitSettledFilterControl() throws Failure {
        Page settled = await(new Predicate<Page>() {
            private final Rect lastBounds = new Rect();
            private long stableSince;

            @Override
            public boolean test(Page page) {
                List<Item> controls = page.targets(FILTER);
                if (!page.logsOpen() || page.hasTitle(FILTER) || !page.targets(RESET).isEmpty()
                        || controls.size() != 1) {
                    lastBounds.setEmpty();
                    return false;
                }
                Rect bounds = controls.get(0).bounds;
                long now = SystemClock.elapsedRealtime();
                // The previous sheet can expose the Logs semantics before its exit motion has finished.
                if (!lastBounds.equals(bounds)) {
                    lastBounds.set(bounds);
                    stableSince = now;
                }
                return now - stableSince >= FILTER_ANCHOR_STABLE_MS;
            }
        });
        return unique(settled.targets(FILTER));
    }

    private boolean selection(Item sheet, String expected) throws Failure {
        boolean known = false;
        for (String level : LEVELS) {
            Item choice = unique(sheet.targets(level));
            if (choice.isSelected()) {
                if (known || !level.equals(expected)) {
                    throw new Failure("filter-selection");
                }
                known = true;
            }
        }
        return known;
    }

    private boolean observeEmpty(String expected) throws Failure {
        return waitFor(page -> expected.equals(page.emptyState()), 6000) != null;
    }

    private Item findLogcat() throws Failure {
        Rect displayTouchable = touchBounds();
        Page ready = waitFor(page -> page.generalRoute() && page.generalListCount > 0, WAIT_MS);
        if (ready == null) {
            throw new Failure("general-list-unavailable");
        }
        ready.requireGeneralList();
        Page initial = snapshot(true);
        try {
            initial.requireGeneralList();
            generalListIdentity = initial.retainedGeneralList;
            Page current = initial;
            Item visibleLogcat = visiblePageLogcat(current, displayTouchable);
            if (visibleLogcat != null) {
                return visibleLogcat;
            }
            for (int step = 0; step <= MAX_SCROLL_STEPS; step++) {
                if (logcatReady(current, displayTouchable)) {
                    return unique(current.generalList.targets(LOGCAT));
                }
                if (step == MAX_SCROLL_STEPS || (!current.generalScrollForward && logcatBounds != null)) {
                    break;
                }
                if (!current.generalScrollForward) {
                    throw new Failure("general-scroll-unavailable");
                }
                generalScrollActions++;
                if (!generalListIdentity.performAction(AccessibilityNodeInfo.ACTION_SCROLL_FORWARD)) {
                    throw new Failure("general-scroll-rejected");
                }
                current = awaitGeneralScroll(current, displayTouchable);
            }
            throw new Failure(logcatBounds == null ? "missing-control" : "unsafe-logcat-bounds");
        } finally {
            generalListIdentity = null;
            initial.releaseNodes();
        }
    }

    private Page awaitGeneralScroll(Page before, Rect displayTouchable) throws Failure {
        Page next = waitFor(page -> page.generalRoute() && page.generalListCount == 1
                && logcatReady(page, displayTouchable), POST_SCROLL_WAIT_MS);
        if (next == null) {
            next = snapshot();
        }
        next.requireGeneralList();
        if (next.generalAdvancedFrom(before)) {
            generalScrollMoves++;
        } else if (!logcatReady(next, displayTouchable)) {
            // Never issue another action without observing forward progress on the same list.
            throw new Failure("general-scroll-no-movement");
        }
        return next;
    }

    private boolean logcatReady(Page page, Rect displayTouchable) {
        List<Item> found = page.generalList.targets(LOGCAT);
        return found.size() > 1 || found.size() == 1
                && safeToggle(found.get(0).bounds, page.generalList.bounds, displayTouchable);
    }

    private Item visiblePageLogcat(Page page, Rect displayTouchable) {
        List<Item> found = page.targets(LOGCAT);
        if (found.size() != 1) {
            return null;
        }
        Item item = found.get(0);
        return safeToggle(item.bounds, page.generalList.bounds, displayTouchable) ? item : null;
    }

    private Item control(String label, int direction) throws Failure {
        int attempts = direction == 0 ? 0 : MAX_SCROLL_STEPS;
        for (int attempt = 0; attempt <= attempts; attempt++) {
            Page page = await(candidate -> !candidate.targets(label).isEmpty()
                    || (direction != 0 && !candidate.scrollBounds().isEmpty()));
            List<Item> found = page.targets(label);
            if (page.toolsOpen() && found.isEmpty()) {
                Page refreshed = snapshot(false, true);
                if (refreshed.toolsOpen()) {
                    page = refreshed;
                    found = page.targets(label);
                }
            }
            if (found.size() > 1) {
                throw new Failure("ambiguous-control");
            }
            if (found.size() == 1) {
                return found.get(0);
            }
            if (attempt == attempts) {
                break;
            }
            Rect pane = page.scrollBounds();
            if (pane.isEmpty()) {
                throw new Failure("scroll-area-unavailable");
            }
            swipe(pane, direction);
            Page afterSwipe = waitFor(candidate -> !candidate.targets(label).isEmpty(), POST_SCROLL_WAIT_MS);
            if (afterSwipe != null) {
                return unique(afterSwipe.targets(label));
            }
        }
        throw new Failure("missing-control");
    }

    private boolean safeToggle(Rect row, Rect pane, Rect displayTouchable) {
        Rect safe = new Rect(pane);
        if (!safe.intersect(displayTouchable)) {
            safe.setEmpty();
        }
        logcatBounds = new Rect(row);
        logcatTapArea = safe;
        return !safe.isEmpty()
                && pane.left <= row.left && row.right <= pane.right
                && safe.left < row.centerX() && row.centerX() < safe.right
                && safe.top < row.top && row.bottom < safe.bottom;
    }

    private Page await(Predicate<Page> ready) throws Failure {
        Page page = waitFor(ready, WAIT_MS);
        if (page == null) {
            throw new Failure("ui-wait-timeout");
        }
        return page;
    }

    private Page waitFor(Predicate<Page> ready, long duration) throws Failure {
        long until = Math.min(deadline, SystemClock.elapsedRealtime() + duration);
        while (SystemClock.elapsedRealtime() < until) {
            Page page = snapshot();
            if (SystemClock.elapsedRealtime() >= deadline) {
                throw new Failure("session-deadline");
            }
            if (ready.test(page)) {
                return page;
            }
            SystemClock.sleep(200);
        }
        return null;
    }

    private Page snapshot() throws Failure {
        return snapshot(false);
    }

    private Page snapshot(boolean retainNodes) throws Failure {
        return snapshot(retainNodes, false);
    }

    private Page snapshot(boolean retainNodes, boolean refreshToolButtons) throws Failure {
        Page page = new Page(retainNodes, refreshToolButtons);
        AccessibilityNodeInfo root = automation.getRootInActiveWindow();
        if (root == null) {
            return page;
        }
        try {
            page.add(root, null, 0);
            if (!page.nodes.isEmpty()) {
                hierarchyCount++;
            }
            return page;
        } catch (Failure | RuntimeException failure) {
            page.releaseNodes();
            throw failure;
        } finally {
            root.recycle();
        }
    }

    private Rect touchBounds() throws Failure {
        try {
            Context visual = getTargetContext().createWindowContext(
                    display, WindowManager.LayoutParams.TYPE_APPLICATION, null);
            WindowMetrics metrics = visual.getSystemService(WindowManager.class).getMaximumWindowMetrics();
            if (!new Rect(0, 0, displaySize.x, displaySize.y).equals(metrics.getBounds())) {
                throw new Failure("touch-geometry-unavailable");
            }
            Insets insets = metrics.getWindowInsets().getInsetsIgnoringVisibility(WindowInsets.Type.systemBars()
                    | WindowInsets.Type.systemGestures() | WindowInsets.Type.mandatorySystemGestures()
                    | WindowInsets.Type.displayCutout());
            Rect safe = new Rect(insets.left, insets.top, displaySize.x - insets.right, displaySize.y - insets.bottom);
            if (safe.isEmpty()) {
                throw new Failure("touch-geometry-unavailable");
            }
            return safe;
        } catch (RuntimeException unavailable) {
            throw new Failure("touch-geometry-unavailable");
        }
    }

    private Page navigate(
            String label,
            int direction,
            Predicate<Page> ready,
            String confirmMark) throws Failure {
        for (int attempt = 0; attempt < 3; attempt++) {
            Item item = control(label, direction);
            if (attempt == 0) {
                tap(item, label);
            } else {
                touchTap(item);
            }
            Page page = waitFor(ready, attempt == 0 ? 6_000 : 4_000);
            if (page != null) {
                mark(confirmMark);
                return page;
            }
            SystemClock.sleep(300);
        }
        Page page = await(ready);
        mark(confirmMark);
        return page;
    }

    private void touchTap(Item item) throws Failure {
        long down = SystemClock.uptimeMillis();
        touch(down, MotionEvent.ACTION_DOWN, item.bounds.centerX(), item.bounds.centerY(), false);
        touch(down, MotionEvent.ACTION_UP, item.bounds.centerX(), item.bounds.centerY(), true);
    }

    private void tap(Item item, String label) throws Failure {
        touchTap(item);
        actions.add(label);
    }

    private void swipe(Rect pane, int direction) throws Failure {
        int top = pane.top + pane.height() / 5;
        int bottom = pane.bottom - pane.height() / 5;
        int from = direction > 0 ? bottom : top;
        int to = direction > 0 ? top : bottom;
        long down = SystemClock.uptimeMillis();
        touch(down, MotionEvent.ACTION_DOWN, pane.centerX(), from, false);
        for (int i = 1; i <= 10; i++) {
            SystemClock.sleep(Math.max(0, down + i * 35 - SystemClock.uptimeMillis()));
            touch(down, MotionEvent.ACTION_MOVE, pane.centerX(), from + (to - from) * i / 10, false);
        }
        SystemClock.sleep(200);
        touch(down, MotionEvent.ACTION_UP, pane.centerX(), to, true);
        SystemClock.sleep(250);
        swipes++;
    }

    private void touch(long down, int action, int x, int y, boolean sync) throws Failure {
        if (SystemClock.elapsedRealtime() >= deadline) {
            throw new Failure("session-deadline");
        }
        MotionEvent event = MotionEvent.obtain(down, SystemClock.uptimeMillis(), action, x, y, 0);
        event.setSource(InputDevice.SOURCE_TOUCHSCREEN);
        try {
            if (!automation.injectInputEvent(event, sync)) {
                throw new Failure("input-rejected");
            }
        } finally {
            event.recycle();
        }
    }

    private void back() throws Failure {
        long time = SystemClock.uptimeMillis();
        if (SystemClock.elapsedRealtime() >= deadline) {
            throw new Failure("session-deadline");
        }
        if (!automation.injectInputEvent(new KeyEvent(time, time, KeyEvent.ACTION_DOWN, KeyEvent.KEYCODE_BACK, 0), false)
                || !automation.injectInputEvent(new KeyEvent(time, time, KeyEvent.ACTION_UP, KeyEvent.KEYCODE_BACK, 0), true)) {
            throw new Failure("input-rejected");
        }
    }

    private void mark(String stage) {
        phase = stage;
        Bundle progress = new Bundle();
        progress.putString("phase", phase);
        sendStatus(0, progress);
    }

    private Bundle receipt(String status) {
        Bundle result = new Bundle();
        result.putInt("schema", 4);
        result.putString("status", status);
        result.putString("phase", phase);
        result.putString("actions", actions.isEmpty() ? "none" : String.join(",", actions));
        result.putInt("hierarchies", hierarchyCount);
        result.putInt("swipes", swipes);
        result.putInt("generalScrollActions", generalScrollActions);
        result.putInt("generalScrollMoves", generalScrollMoves);
        result.putBoolean("consentPrompted", consentPrompted);
        result.putBoolean("restatementVerified", restatementVerified);
        result.putBoolean("realConsentCompleted", consentCompleted);
        result.putBoolean("logcatChecked", logcatChecked);
        result.putBoolean("logsOpened", logsOpened);
        result.putBoolean("warningSelected", warningSelected);
        result.putBoolean("resetSelected", resetSelected);
        result.putBoolean("emptyTransition", emptyTransition);
        if (logcatBounds != null) {
            result.putString("logcatBounds", logcatBounds.toShortString());
            result.putString("logcatTapArea", logcatTapArea.toShortString());
        }
        return result;
    }

    private static Item unique(List<Item> nodes) throws Failure {
        if (nodes.size() != 1) {
            throw new Failure(nodes.isEmpty() ? "missing-control" : "ambiguous-control");
        }
        return nodes.get(0);
    }

    private static boolean supportsScrollForward(AccessibilityNodeInfo node) {
        return node.getActionList().stream()
                .anyMatch(action -> action.getId() == AccessibilityNodeInfo.ACTION_SCROLL_FORWARD);
    }

    private static void approve(Set<String> labels, CharSequence original) {
        if (original == null || original.length() > 4096) {
            return;
        }
        for (String line : original.toString().split("\\r\\n|\\r|\\n")) {
            if (LABELS.contains(line)) {
                labels.add(line);
            }
        }
    }

    private final class Page {
        final List<Item> nodes = new ArrayList<>();
        private final boolean retainNodes;
        private final boolean refreshToolButtons;
        private int visited;
        private int editorCount;
        private Item editor;
        private AccessibilityNodeInfo retainedEditor;
        private AccessibilityNodeInfo retainedConfirm;
        private AccessibilityNodeInfo retainedGeneralList;
        private Item generalList;
        private int generalListCount;
        private boolean generalScrollForward;
        private int[] generalLandmarkTops;
        private int confirmCount;
        private boolean sameEditor;
        private boolean editorFocused;
        private boolean editorSetText;
        private boolean editorTextMatches;

        Page(boolean retainNodes, boolean refreshToolButtons) {
            this.retainNodes = retainNodes;
            this.refreshToolButtons = refreshToolButtons;
        }

        void releaseNodes() {
            if (retainedEditor != null) {
                retainedEditor.recycle();
                retainedEditor = null;
            }
            if (retainedConfirm != null) {
                retainedConfirm.recycle();
                retainedConfirm = null;
            }
            if (retainedGeneralList != null) {
                retainedGeneralList.recycle();
                retainedGeneralList = null;
            }
        }

        boolean restatementVisible() {
            return editorCount == 1 && hasTitle(RESTATE);
        }

        boolean restatementActionReady() {
            return restatementVisible() && sameEditor && editorFocused && editorSetText;
        }

        boolean restatementReadback() {
            return restatementVisible() && sameEditor && editorTextMatches;
        }

        boolean confirmationReady() {
            return restatementReadback() && confirmCount == 1 && targets(CONFIRM).size() == 1;
        }

        void add(AccessibilityNodeInfo node, Item parent, int depth) throws Failure {
            if (++visited > MAX_NODES || depth >= MAX_DEPTH) {
                throw new Failure("hierarchy-limit");
            }
            // Re-read unlabeled button wrappers before treating an expected Tools control as missing.
            boolean refresh = refreshToolButtons && isUnnamedButton(node);
            if (refresh && !node.refresh()) {
                return;
            }
            CharSequence owner = node.getPackageName();
            if (!node.isVisibleToUser() || owner == null || !APP.contentEquals(owner)) {
                return;
            }
            Item item = new Item(this, parent, node);
            nodes.add(item);
            CharSequence role = node.getClassName();
            if ((retainNodes || consentField != null || "open-restatement".equals(phase))
                    && node.isEditable() && item.enabled && !item.bounds.isEmpty() && role != null
                    && "android.widget.EditText".contentEquals(role)) {
                editorCount++;
                if (editorCount == 1) {
                    editor = item;
                    sameEditor = consentField != null && consentField.equals(node);
                    editorFocused = node.isFocused();
                    editorSetText = node.getActionList().stream()
                            .anyMatch(action -> action.getId() == AccessibilityNodeInfo.ACTION_SET_TEXT);
                    CharSequence text = node.getText();
                    editorTextMatches = text != null && STATEMENT.contentEquals(text);
                    if (retainNodes) {
                        retainedEditor = AccessibilityNodeInfo.obtain(node);
                    }
                }
            }
            if (item.clickAction) {
                confirmCount++;
                if (retainNodes && confirmCount == 1) {
                    retainedConfirm = AccessibilityNodeInfo.obtain(node);
                }
            }
            for (int i = 0; i < node.getChildCount(); i++) {
                if (visited >= MAX_NODES) {
                    throw new Failure("hierarchy-limit");
                }
                AccessibilityNodeInfo child = refresh ? node.getChild(i, 0) : node.getChild(i);
                if (child == null) {
                    visited++;
                    continue;
                }
                try {
                    add(child, item, depth + 1);
                } finally {
                    child.recycle();
                }
            }
            item.end = nodes.size();
            if ("enable-logcat".equals(phase) && item.enabled && item.scrollable && !item.bounds.isEmpty()) {
                noteGeneralList(node, item);
            }
        }

        private void noteGeneralList(AccessibilityNodeInfo node, Item item) {
            if (generalListIdentity != null && !generalListIdentity.equals(node)) {
                return;
            }
            int[] tops = new int[GENERAL_LANDMARKS.size()];
            Arrays.fill(tops, Integer.MAX_VALUE);
            for (Item child : item.nodes()) {
                if (child == item || child.bounds.isEmpty() || !Rect.intersects(child.bounds, item.bounds)) {
                    continue;
                }
                for (String label : child.labels) {
                    int index = GENERAL_LANDMARKS.indexOf(label);
                    if (index >= 0) {
                        tops[index] = Math.min(tops[index], child.bounds.top);
                    }
                }
            }
            if (generalListIdentity == null && Arrays.stream(tops).allMatch(top -> top == Integer.MAX_VALUE)) {
                return;
            }
            if (++generalListCount == 1) {
                generalList = item;
                generalLandmarkTops = tops;
                generalScrollForward = supportsScrollForward(node);
                if (retainNodes) {
                    retainedGeneralList = AccessibilityNodeInfo.obtain(node);
                }
            }
        }

        private boolean generalRoute() {
            return hasTitle(GENERAL) && targets(GENERAL).isEmpty();
        }

        private boolean generalSettingsOpen() {
            return generalRoute() && hasTitle("Startup and background");
        }

        private int bottomNavTop() {
            int top = Integer.MAX_VALUE;
            for (Item item : nodes) {
                if (!item.clickable || item.bounds.isEmpty() || item.bounds.top < displaySize.y * 2 / 3) {
                    continue;
                }
                if (item.labels.contains("Profiles") || item.labels.contains(TOOLS) || item.labels.contains(DASHBOARD)) {
                    top = Math.min(top, item.bounds.top);
                }
            }
            return top == Integer.MAX_VALUE ? 0 : top;
        }

        private void requireGeneralList() throws Failure {
            if (generalListCount > 1) {
                throw new Failure("general-list-ambiguous");
            }
            if (!generalRoute() || generalListCount != 1) {
                throw new Failure("general-list-unavailable");
            }
        }

        private boolean generalAdvancedFrom(Page before) {
            int length = GENERAL_LANDMARKS.size();
            int firstBefore = length;
            int firstAfter = length;
            int lastBefore = -1;
            int lastAfter = -1;
            for (int i = 0; i < length; i++) {
                int oldTop = before.generalLandmarkTops[i];
                int newTop = generalLandmarkTops[i];
                if (oldTop != Integer.MAX_VALUE) {
                    firstBefore = Math.min(firstBefore, i);
                    lastBefore = i;
                }
                if (newTop != Integer.MAX_VALUE) {
                    firstAfter = Math.min(firstAfter, i);
                    lastAfter = i;
                    if (oldTop != Integer.MAX_VALUE && newTop < oldTop) {
                        return true;
                    }
                }
            }
            return firstBefore < length && firstAfter < length && firstAfter >= firstBefore
                    && (firstAfter > firstBefore || lastAfter > lastBefore);
        }

        List<Item> targets(String label) {
            return targets(label, 0, nodes.size());
        }

        List<Item> targets(String label, int from, int until) {
            List<Item> result = new ArrayList<>();
            for (int i = from; i < until; i++) {
                Item node = nodes.get(i);
                if (!node.labels.contains(label)) {
                    continue;
                }
                for (Item item = node; item != null && item.start >= from; item = item.parent) {
                    if (item.enabled && item.clickable && !item.bounds.isEmpty()) {
                        if (!result.contains(item)) {
                            result.add(item);
                        }
                        break;
                    }
                }
            }
            return result;
        }

        boolean hasTitle(String label) {
            return nodes.stream().anyMatch(node -> node.labels.contains(label) && !node.clickable && !node.bounds.isEmpty());
        }

        boolean toolsOpen() {
            return hasTitle(TOOLS) && targets(TOOLS).stream().anyMatch(Item::isSelected);
        }

        boolean logsOpen() {
            return hasTitle(LOGS) && (!targets(EXPORT).isEmpty() || hasTitle(EMPTY));
        }

        String emptyState() {
            if (!hasTitle(LOGS) || targets(FILTER).size() != 1 || !targets(RESET).isEmpty()
                    || !targets(CLEAR_SEARCH).isEmpty()) {
                return "";
            }
            boolean empty = hasTitle(EMPTY);
            boolean noMatches = hasTitle(NO_MATCHES);
            return empty == noMatches ? "" : empty ? EMPTY : NO_MATCHES;
        }

        Item sheet() {
            Item best = null;
            for (Item item : nodes) {
                int size = item.end - item.start;
                if ((best == null || size < best.end - best.start)
                        && LEVELS.stream().allMatch(level -> item.nodes().stream()
                                .anyMatch(node -> node.labels.contains(level)))) {
                    best = item;
                }
            }
            return best;
        }

        Rect scrollBounds() {
            Rect best = new Rect();
            for (Item item : nodes) {
                Rect bounds = item.bounds;
                if (item.scrollable && bounds.width() * bounds.height() > best.width() * best.height()) {
                    best.set(bounds);
                }
            }
            return best;
        }
    }

    private final class Item {
        final Page page;
        final Item parent;
        final int start;
        final Rect bounds = new Rect();
        final Set<String> labels = new HashSet<>();
        final boolean enabled;
        final boolean clickable;
        final boolean clickAction;
        final boolean checkable;
        final boolean selected;
        final boolean scrollable;
        int end;

        Item(Page page, Item parent, AccessibilityNodeInfo node) {
            this.page = page;
            this.parent = parent;
            start = page.nodes.size();
            node.getBoundsInScreen(bounds);
            if (bounds.isEmpty() || !bounds.intersect(0, 0, displaySize.x, displaySize.y)) {
                bounds.setEmpty();
            }
            approve(labels, node.getText());
            approve(labels, node.getContentDescription());
            enabled = node.isEnabled();
            clickable = node.isClickable();
            clickAction = "confirm-consent".equals(phase) && labels.contains(CONFIRM) && enabled && clickable
                    && !bounds.isEmpty() && node.getActionList().stream()
                    .anyMatch(action -> action.getId() == AccessibilityNodeInfo.ACTION_CLICK);
            checkable = node.isCheckable();
            selected = node.isSelected() || node.isChecked();
            scrollable = node.isScrollable();
        }

        List<Item> nodes() {
            return page.nodes.subList(start, end);
        }

        List<Item> targets(String label) {
            return page.targets(label, start, end);
        }

        List<Item> checkableDescendants() {
            List<Item> controls = new ArrayList<>();
            for (Item item : nodes()) {
                if (item.checkable) {
                    controls.add(item);
                }
            }
            return controls;
        }

        boolean isSelected() {
            return selected;
        }
    }

    private static final class Failure extends Exception {
        final String kind;

        Failure(String kind) {
            this.kind = kind;
        }
    }
}
