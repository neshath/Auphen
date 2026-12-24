package app.auphen;

import android.accessibilityservice.AccessibilityService;
import android.graphics.Rect;
import android.view.accessibility.AccessibilityNodeInfo;
import app.auphen.core.Role;
import app.auphen.core.Target;
import java.util.ArrayDeque;
import java.util.ArrayList;
import java.util.List;

/** Finds the real controls of the app in front. Positions are in dp. */
final class ScreenReader {
    private static final int MAXIMUM_VISITED = 1500;
    private static final int MAXIMUM_TARGETS = 200;

    record Scan(List<Target> targets, List<AccessibilityNodeInfo> nodes) {
        static final Scan EMPTY = new Scan(List.of(), List.of());
    }

    private ScreenReader() {
    }

    static Scan read(AccessibilityService service, float density) {
        AccessibilityNodeInfo root = service.getRootInActiveWindow();
        if (root == null) {
            return Scan.EMPTY;
        }
        List<Target> targets = new ArrayList<>();
        List<AccessibilityNodeInfo> nodes = new ArrayList<>();
        ArrayDeque<AccessibilityNodeInfo> queue = new ArrayDeque<>(List.of(root));
        Rect bounds = new Rect();
        for (int visited = 0; !queue.isEmpty() && visited < MAXIMUM_VISITED && targets.size() < MAXIMUM_TARGETS; visited++) {
            AccessibilityNodeInfo node = queue.remove();
            if (!node.isVisibleToUser()) {
                continue;
            }
            if (node.isEnabled() && (node.isClickable() || node.isCheckable() || node.isEditable())) {
                node.getBoundsInScreen(bounds);
                if (bounds.width() >= 8 * density && bounds.height() >= 8 * density) {
                    targets.add(new Target(role(node), title(node, 0), new app.auphen.core.Rect(bounds.left / density,
                            bounds.top / density, bounds.width() / density, bounds.height() / density)));
                    nodes.add(node);
                }
            }
            for (int i = 0; i < node.getChildCount(); i++) {
                AccessibilityNodeInfo child = node.getChild(i);
                if (child != null) {
                    queue.add(child);
                }
            }
        }
        return new Scan(targets, nodes);
    }

    private static Role role(AccessibilityNodeInfo node) {
        if (node.isEditable()) {
            return Role.FIELD;
        }
        if (node.isCheckable()) {
            return Role.TOGGLE;
        }
        return String.valueOf(node.getClassName()).endsWith("Button") ? Role.BUTTON : Role.LINK;
    }

    /** The label of a control, or of the first text inside it. */
    private static String title(AccessibilityNodeInfo node, int depth) {
        if (node.isPassword()) {
            return "";
        }
        for (CharSequence text : new CharSequence[]{node.getContentDescription(), node.getText(), node.getHintText()}) {
            if (text != null && !text.toString().isBlank()) {
                return text.toString().trim();
            }
        }
        for (int i = 0; depth < 4 && i < node.getChildCount(); i++) {
            AccessibilityNodeInfo child = node.getChild(i);
            String found = child == null ? "" : title(child, depth + 1);
            if (!found.isEmpty()) {
                return found;
            }
        }
        return "";
    }
}
