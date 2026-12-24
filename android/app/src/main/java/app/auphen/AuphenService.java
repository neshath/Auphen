package app.auphen;

import android.accessibilityservice.AccessibilityButtonController;
import android.accessibilityservice.AccessibilityService;
import android.accessibilityservice.GestureDescription;
import android.graphics.Path;
import android.graphics.PixelFormat;
import android.os.Handler;
import android.os.HandlerThread;
import android.os.Looper;
import android.util.Log;
import android.view.Gravity;
import android.view.View;
import android.view.WindowManager;
import android.view.WindowManager.LayoutParams;
import android.view.accessibility.AccessibilityEvent;
import android.view.accessibility.AccessibilityNodeInfo;
import android.widget.ImageButton;
import app.auphen.core.Engine;
import app.auphen.core.Point;
import app.auphen.core.Target;

/** Shows the overlay above other apps and presses the chosen control. */
public final class AuphenService extends AccessibilityService implements OverlayView.Listener {
    private static final long SCAN_INTERVAL = 1000;
    private static final double FRAME_TIME = 0.030;

    private final Handler main = new Handler(Looper.getMainLooper());
    private HandlerThread reader;
    private Handler background;
    private WindowManager windows;
    private AccessibilityButtonController.AccessibilityButtonCallback buttonCallback;
    private View handle;
    private OverlayView overlay;
    private LayoutParams overlayParams;
    private Engine engine;
    private ScreenReader.Scan scan = ScreenReader.Scan.EMPTY;
    private Engine.Frame frame = Engine.Frame.EMPTY;
    private double lastFrame;
    private boolean busy;

    private final Runnable scanAgain = new Runnable() {
        @Override
        public void run() {
            if (overlay == null) {
                return;
            }
            float density = getResources().getDisplayMetrics().density;
            background.post(() -> {
                ScreenReader.Scan next = ScreenReader.read(AuphenService.this, density);
                main.post(() -> show(next));
            });
            main.postDelayed(this, SCAN_INTERVAL);
        }
    };

    @Override
    protected void onServiceConnected() {
        windows = getSystemService(WindowManager.class);
        reader = new HandlerThread("auphen-reader");
        reader.start();
        background = new Handler(reader.getLooper());
        buttonCallback = new AccessibilityButtonController.AccessibilityButtonCallback() {
            @Override
            public void onClicked(AccessibilityButtonController controller) {
                toggle();
            }
        };
        getAccessibilityButtonController().registerAccessibilityButtonCallback(buttonCallback);
        addHandle();
    }

    /** A large button at the edge of the screen that opens the dial. */
    private void addHandle() {
        float density = getResources().getDisplayMetrics().density;
        ImageButton button = new ImageButton(this);
        button.setImageResource(R.drawable.ic_auphen);
        button.setBackgroundResource(R.drawable.handle);
        button.setContentDescription(getString(R.string.open_overlay));
        button.setOnClickListener(view -> toggle());
        LayoutParams params = params(LayoutParams.FLAG_NOT_FOCUSABLE);
        params.width = params.height = Math.round(64 * density);
        params.gravity = Gravity.END | Gravity.CENTER_VERTICAL;
        windows.addView(button, params);
        handle = button;
    }

    private static LayoutParams params(int flags) {
        return new LayoutParams(LayoutParams.MATCH_PARENT, LayoutParams.MATCH_PARENT, LayoutParams.TYPE_ACCESSIBILITY_OVERLAY,
                flags, PixelFormat.TRANSLUCENT);
    }

    private void toggle() {
        if (overlay != null) {
            onClose();
            return;
        }
        engine = new Engine(Settings.load(this));
        scan = ScreenReader.Scan.EMPTY;
        frame = Engine.Frame.EMPTY;
        overlay = new OverlayView(this, engine, this);
        overlayParams = params(LayoutParams.FLAG_NOT_FOCUSABLE | LayoutParams.FLAG_LAYOUT_IN_SCREEN | LayoutParams.FLAG_LAYOUT_NO_LIMITS);
        overlayParams.layoutInDisplayCutoutMode = LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_SHORT_EDGES;
        handle.setVisibility(View.GONE);
        windows.addView(overlay, overlayParams);
        overlay.post(() -> {
            if (overlay != null) {
                engine.open(overlay.area(), overlay.pointer());
                overlay.invalidate();
                scanAgain.run();
            }
        });
    }

    @Override
    public void onClose() {
        if (overlay == null) {
            return;
        }
        engine.close();
        main.removeCallbacks(scanAgain);
        windows.removeView(overlay);
        overlay = null;
        handle.setVisibility(View.VISIBLE);
    }

    private void show(ScreenReader.Scan next) {
        // While a click is on its way, the old list still says what was chosen.
        if (overlay != null && !busy) {
            scan = next;
            overlay.setTargets(next.targets());
        }
    }

    @Override
    public Engine.Frame onFrame(Point pointer, double now) {
        // The engine expects about 30 updates a second, whatever the screen refresh rate is.
        if (engine.isOpen() && !busy && now - lastFrame >= FRAME_TIME) {
            lastFrame = now;
            frame = engine.update(pointer, scan.targets(), now);
            if (frame.activate() >= 0) {
                int index = frame.activate();
                // Not while drawing, because pressing can change windows.
                busy = true;
                main.post(() -> press(index));
            }
        }
        return frame;
    }

    @Override
    public void onLifted() {
        engine.lifted();
    }

    @Override
    public void onMouseClick(Point at) {
        int index = busy ? -1 : engine.click(at, scan.targets(), System.nanoTime() / 1e9);
        if (index >= 0) {
            busy = true;
            press(index);
        }
    }

    private void press(int index) {
        Target target = scan.targets().get(index);
        Log.i("Auphen", "pressing a " + target.role());
        if (scan.nodes().get(index).performAction(AccessibilityNodeInfo.ACTION_CLICK)) {
            pressed();
            return;
        }
        // Some apps ignore the request, so tap the screen instead and let the tap pass through the overlay.
        if (overlay == null) {
            busy = false;
            return;
        }
        float density = getResources().getDisplayMetrics().density;
        Point center = target.frame().center();
        overlayParams.flags |= LayoutParams.FLAG_NOT_TOUCHABLE;
        windows.updateViewLayout(overlay, overlayParams);
        Path path = new Path();
        path.moveTo((float) center.x() * density, (float) center.y() * density);
        GestureDescription tap = new GestureDescription.Builder()
                .addStroke(new GestureDescription.StrokeDescription(path, 40, 60)).build();
        if (!dispatchGesture(tap, new GestureResultCallback() {
            @Override
            public void onCompleted(GestureDescription description) {
                pressed();
            }

            @Override
            public void onCancelled(GestureDescription description) {
                pressed();
            }
        }, main)) {
            pressed();
        }
    }

    private void pressed() {
        busy = false;
        if (overlay == null) {
            return;
        }
        overlayParams.flags &= ~LayoutParams.FLAG_NOT_TOUCHABLE;
        windows.updateViewLayout(overlay, overlayParams);
        engine.activated(overlay.pointer(), System.nanoTime() / 1e9);
        main.removeCallbacks(scanAgain);
        main.postDelayed(scanAgain, 250);
    }

    @Override
    public void onAccessibilityEvent(AccessibilityEvent event) {
        // The screen is read only while the overlay is open.
    }

    @Override
    public void onInterrupt() {
        onClose();
    }

    @Override
    public void onDestroy() {
        if (windows != null) {
            onClose();
            getAccessibilityButtonController().unregisterAccessibilityButtonCallback(buttonCallback);
            windows.removeView(handle);
            reader.quitSafely();
        }
        super.onDestroy();
    }
}
