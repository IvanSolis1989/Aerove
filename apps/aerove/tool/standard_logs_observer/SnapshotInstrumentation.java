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
import android.util.Base64;
import android.util.Xml;
import android.view.Display;
import android.view.WindowInsets;
import android.view.WindowManager;
import android.view.WindowMetrics;
import android.view.accessibility.AccessibilityNodeInfo;

import org.xmlpull.v1.XmlSerializer;

import java.io.IOException;
import java.io.StringWriter;
import java.nio.charset.StandardCharsets;
import java.util.Arrays;
import java.util.HashSet;
import java.util.LinkedHashSet;
import java.util.Set;

public final class SnapshotInstrumentation extends Instrumentation {
    private static final String APP = "com.follow.clash.dev";
    private static final int MAX_NODES = 512;
    private static final int MAX_DEPTH = 64;
    private static final int MAX_XML_BYTES = 256 * 1024;
    private static final Set<String> LABELS = new HashSet<>(Arrays.asList(
            "Logs", "Export logs", "No Logs yet", "No matching results", "Filter", "Tools",
            "General", "Logcat", "More", "Resources", "Close", "Back", "Clear search",
            "Reset", "debug", "info", "warning", "error", "silent"));
    private boolean measureLogcatTouch;

    @Override
    public void onCreate(Bundle arguments) {
        super.onCreate(arguments);
        measureLogcatTouch = arguments != null && "logcat".equals(arguments.getString("geometry"));
        start();
    }

    @Override
    public void onStart() {
        try {
            finish(Activity.RESULT_OK, snapshot());
        } catch (TouchGeometryUnavailable unavailable) {
            finish(Activity.RESULT_CANCELED, receipt("touch-geometry-unavailable"));
        } catch (SnapshotLimit limit) {
            finish(Activity.RESULT_CANCELED, receipt("limit"));
        } catch (IOException | RuntimeException failure) {
            finish(Activity.RESULT_CANCELED, receipt("snapshot-error"));
        }
    }

    private Bundle snapshot() throws IOException, SnapshotLimit, TouchGeometryUnavailable {
        UiAutomation automation = getUiAutomation(UiAutomation.FLAG_DONT_SUPPRESS_ACCESSIBILITY_SERVICES);
        if (automation == null) {
            throw new IllegalStateException();
        }
        AccessibilityServiceInfo info = automation.getServiceInfo();
        info.flags |= AccessibilityServiceInfo.FLAG_INCLUDE_NOT_IMPORTANT_VIEWS;
        automation.setServiceInfo(info);
        AccessibilityNodeInfo root = automation.getRootInActiveWindow();
        if (root == null) {
            return receipt("empty");
        }
        try {
            CharSequence owner = root.getPackageName();
            if (owner == null || !APP.contentEquals(owner)) {
                return receipt("foreign-window");
            }
            DisplayManager displays = getTargetContext().getSystemService(DisplayManager.class);
            Display display = displays.getDisplay(Display.DEFAULT_DISPLAY);
            Point size = new Point();
            display.getRealSize(size);
            if (size.x <= 0 || size.y <= 0 || size.x > 8192 || size.y > 8192) {
                throw new IllegalStateException();
            }
            StringWriter output = new StringWriter();
            XmlSerializer xml = Xml.newSerializer();
            xml.setOutput(output);
            xml.startTag(null, "hierarchy");
            Tree tree = new Tree(xml, size);
            tree.write(root, 0);
            xml.endTag(null, "hierarchy");
            xml.flush();
            if (tree.written == 0) {
                return receipt("empty");
            }
            byte[] payload = output.toString().getBytes(StandardCharsets.UTF_8);
            if (payload.length > MAX_XML_BYTES) {
                throw new SnapshotLimit();
            }
            Bundle result = receipt("tree");
            result.putString("package", APP);
            result.putInt("width", size.x);
            result.putInt("height", size.y);
            result.putInt("nodes", tree.written);
            result.putString("tree", Base64.encodeToString(payload, Base64.NO_WRAP));
            if (measureLogcatTouch) {
                result.putString("touchBounds", touchBounds(display, size).toShortString());
            }
            return result;
        } finally {
            root.recycle();
        }
    }

    private Rect touchBounds(Display display, Point size) throws TouchGeometryUnavailable {
        try {
            Context visual = getTargetContext().createWindowContext(
                    display, WindowManager.LayoutParams.TYPE_APPLICATION, null);
            WindowMetrics metrics = visual.getSystemService(WindowManager.class).getMaximumWindowMetrics();
            if (!new Rect(0, 0, size.x, size.y).equals(metrics.getBounds())) {
                throw new TouchGeometryUnavailable();
            }
            Insets insets = metrics.getWindowInsets().getInsetsIgnoringVisibility(WindowInsets.Type.systemBars()
                    | WindowInsets.Type.systemGestures() | WindowInsets.Type.mandatorySystemGestures()
                    | WindowInsets.Type.displayCutout());
            Rect safe = new Rect(insets.left, insets.top, size.x - insets.right, size.y - insets.bottom);
            if (safe.isEmpty()) {
                throw new TouchGeometryUnavailable();
            }
            return safe;
        } catch (RuntimeException unavailable) {
            throw new TouchGeometryUnavailable();
        }
    }

    private static Bundle receipt(String status) {
        Bundle result = new Bundle();
        result.putInt("schema", 1);
        result.putString("status", status);
        return result;
    }

    private static String approvedLabel(CharSequence original) {
        if (original == null || original.length() > 4096) {
            return "";
        }
        Set<String> labels = new LinkedHashSet<>();
        for (String line : original.toString().split("\\r\\n|\\r|\\n")) {
            if (LABELS.contains(line)) {
                labels.add(line);
            }
        }
        return String.join("\n", labels);
    }

    private static final class SnapshotLimit extends Exception {}
    private static final class TouchGeometryUnavailable extends Exception {}

    private static final class Tree {
        private final XmlSerializer xml;
        private final Point size;
        private int visited;
        private int written;

        Tree(XmlSerializer xml, Point size) {
            this.xml = xml;
            this.size = size;
        }

        void write(AccessibilityNodeInfo node, int depth) throws IOException, SnapshotLimit {
            if (++visited > MAX_NODES || depth >= MAX_DEPTH) {
                throw new SnapshotLimit();
            }
            CharSequence owner = node.getPackageName();
            if (!node.isVisibleToUser() || owner == null || !APP.contentEquals(owner)) {
                return;
            }
            written++;
            Rect bounds = new Rect();
            node.getBoundsInScreen(bounds);
            if (bounds.isEmpty() || !bounds.intersect(0, 0, size.x, size.y)) {
                bounds.setEmpty();
            }
            xml.startTag(null, "node");
            xml.attribute(null, "package", APP);
            xml.attribute(null, "bounds", bounds.toShortString());
            xml.attribute(null, "text", approvedLabel(node.getText()));
            xml.attribute(null, "content-desc", approvedLabel(node.getContentDescription()));
            xml.attribute(null, "enabled", Boolean.toString(node.isEnabled()));
            xml.attribute(null, "clickable", Boolean.toString(node.isClickable()));
            xml.attribute(null, "checkable", Boolean.toString(node.isCheckable()));
            xml.attribute(null, "checked", Boolean.toString(node.isChecked()));
            xml.attribute(null, "selected", Boolean.toString(node.isSelected()));
            xml.attribute(null, "scrollable", Boolean.toString(node.isScrollable()));

            int count = node.getChildCount();
            if (count > MAX_NODES - visited) {
                throw new SnapshotLimit();
            }
            for (int i = 0; i < count; i++) {
                if (visited >= MAX_NODES) {
                    throw new SnapshotLimit();
                }
                AccessibilityNodeInfo child = node.getChild(i);
                if (child == null) {
                    visited++;
                    continue;
                }
                try {
                    write(child, depth + 1);
                } finally {
                    child.recycle();
                }
            }
            xml.endTag(null, "node");
        }
    }
}
