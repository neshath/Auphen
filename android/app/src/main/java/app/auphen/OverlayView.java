package app.auphen;

import android.annotation.SuppressLint;
import android.content.Context;
import android.graphics.Canvas;
import android.graphics.Color;
import android.graphics.DashPathEffect;
import android.graphics.Paint;
import android.graphics.Path;
import android.graphics.RadialGradient;
import android.graphics.Shader;
import android.text.TextPaint;
import android.text.TextUtils;
import android.view.HapticFeedbackConstants;
import android.view.InputDevice;
import android.view.MotionEvent;
import android.view.View;
import app.auphen.core.Engine;
import app.auphen.core.Point;
import app.auphen.core.Rect;
import app.auphen.core.Target;
import java.util.List;

/** Draws the dial and glowing paths, and turns touches into a pointer that starts at the dial. */
@SuppressLint("ViewConstructor")
final class OverlayView extends View {
    interface Listener {
        /** @return what to draw now */
        Engine.Frame onFrame(Point pointer, double now);

        void onLifted();

        void onMouseClick(Point at);

        void onClose();
    }

    private static final int TEAL = 0xFF35EAD2, VIOLET = 0xFFA678FF, BLUE = 0xFF5AAAFF, PEARL = 0xFFE6F7FF, INK = 0xFF08101A;

    private final Listener listener;
    private final Engine engine;
    private final float density = getResources().getDisplayMetrics().density;
    private final Paint paint = new Paint(Paint.ANTI_ALIAS_FLAG);
    private final TextPaint text = new TextPaint(Paint.ANTI_ALIAS_FLAG);
    private final int[] place = new int[2];
    private List<Target> targets = List.of();
    private Point touchStart;
    private Point touch;
    private Point mouse;
    private boolean wasLocked;

    OverlayView(Context context, Engine engine, Listener listener) {
        super(context);
        this.engine = engine;
        this.listener = listener;
        setContentDescription(context.getString(R.string.overlay_description));
    }

    void setTargets(List<Target> targets) {
        this.targets = targets;
    }

    /** The overlay in dp, in the same coordinates as the targets. */
    Rect area() {
        getLocationOnScreen(place);
        return new Rect(place[0] / density, place[1] / density, getWidth() / density, getHeight() / density);
    }

    /** Sliding a finger anywhere moves the pointer away from the dial by the same amount. */
    Point pointer() {
        Point dial = area().center();
        if (mouse != null) {
            return mouse;
        }
        return touch == null ? dial : new Point(dial.x() + touch.x() - touchStart.x(), dial.y() + touch.y() - touchStart.y());
    }

    private Point at(MotionEvent event) {
        return new Point(event.getRawX() / density, event.getRawY() / density);
    }

    @Override
    @SuppressLint("ClickableViewAccessibility")
    public boolean onTouchEvent(MotionEvent event) {
        boolean isMouse = event.isFromSource(InputDevice.SOURCE_MOUSE);
        switch (event.getActionMasked()) {
            case MotionEvent.ACTION_DOWN -> {
                if (isMouse) {
                    mouse = at(event);
                    if (event.getButtonState() == MotionEvent.BUTTON_SECONDARY) {
                        listener.onClose();
                    } else {
                        listener.onMouseClick(mouse);
                    }
                } else {
                    mouse = null;
                    touchStart = touch = at(event);
                }
            }
            case MotionEvent.ACTION_POINTER_DOWN -> listener.onClose();
            case MotionEvent.ACTION_MOVE -> {
                if (isMouse) {
                    mouse = at(event);
                } else if (touch != null) {
                    touch = at(event);
                }
            }
            case MotionEvent.ACTION_UP, MotionEvent.ACTION_CANCEL -> {
                if (!isMouse) {
                    touch = null;
                    listener.onLifted();
                }
            }
            default -> {
            }
        }
        return true;
    }

    @Override
    public boolean onHoverEvent(MotionEvent event) {
        mouse = at(event);
        return true;
    }

    @Override
    protected void onDraw(Canvas canvas) {
        double now = System.nanoTime() / 1e9;
        Engine.Frame frame = listener.onFrame(pointer(), now);
        if (!engine.isOpen()) {
            return;
        }
        boolean locked = frame.lock() >= 1;
        if (locked && !wasLocked) {
            performHapticFeedback(HapticFeedbackConstants.LONG_PRESS);
        }
        wasLocked = locked;

        Rect area = area();
        canvas.save();
        canvas.scale(density, density);
        canvas.translate((float) -area.x(), (float) -area.y());
        Point dial = area.center();
        for (int i = Math.min(frame.ranked().size(), targets.size()) - 1; i >= 0; i--) {
            int index = frame.ranked().get(i);
            if (index < targets.size()) {
                drawPath(canvas, dial, targets.get(index).frame(), i, now);
            }
        }
        drawDial(canvas, dial, (float) frame.click(), now);
        drawPanel(canvas, area, dial, frame);
        canvas.restore();
        postInvalidateOnAnimation();
    }

    private void stroke(int color, float alpha, float width) {
        paint.setShader(null);
        paint.setPathEffect(null);
        paint.setStyle(Paint.Style.STROKE);
        paint.setStrokeCap(Paint.Cap.ROUND);
        paint.setStrokeWidth(width);
        paint.setColor(color);
        paint.setAlpha(Math.round(255 * alpha));
    }

    private void fill(int color, float alpha) {
        stroke(color, alpha, 0);
        paint.setStyle(Paint.Style.FILL);
    }

    private void drawPath(Canvas canvas, Point dial, Rect frame, int index, double now) {
        Point c = frame.center();
        double dx = dial.x() - c.x(), dy = dial.y() - c.y();
        // End at the edge of the button, so its label stays readable.
        double scale = Math.min(1, Math.min(frame.w() / 2 / Math.max(Math.abs(dx), 1e-6), frame.h() / 2 / Math.max(Math.abs(dy), 1e-6)));
        double ex = c.x() + dx * scale, ey = c.y() + dy * scale;
        double reach = Math.max(1, Math.hypot(ex - dial.x(), ey - dial.y()));
        double rim = Math.min(70, reach * 0.8);
        double sx = dial.x() + (ex - dial.x()) / reach * rim, sy = dial.y() + (ey - dial.y()) / reach * rim;
        double distance = Math.max(1, Math.hypot(ex - sx, ey - sy));
        double tx = (ex - sx) / distance, ty = (ey - sy) / distance;
        double side = index % 2 == 0 ? 1 : -1, phase = now * 0.2 + index * 0.72;
        double bend = Math.min(Math.max(24, Math.min(140, distance * 0.18)), distance * 0.4);
        double twist = bend * Math.sin(phase) * side, lane = bend * 0.16 * Math.sin(index * 1.73) * side;
        Path path = new Path();
        path.moveTo((float) sx, (float) sy);
        path.cubicTo((float) (sx + tx * distance * 0.30 - ty * twist), (float) (sy + ty * distance * 0.30 + tx * twist),
                (float) (ex - tx * distance * 0.28 - ty * lane), (float) (ey - ty * distance * 0.28 + tx * lane), (float) ex, (float) ey);

        boolean selected = index == 0;
        int color = c.x() > dial.x() + 24 ? VIOLET : c.x() < dial.x() - 24 ? TEAL : BLUE;
        // Width, alpha and color, from the outer glow to the bright core. The dark one helps on light apps.
        float[][] layers = selected ? new float[][]{{22, 0.14f}, {11, 0.28f}, {6, 1}, {2, 1}} : new float[][]{{4.5f, 0.24f}, {1.8f, 0.85f}};
        int[] colors = selected ? new int[]{color, INK, color, Color.WHITE} : new int[]{INK, color};
        for (int i = 0; i < layers.length; i++) {
            stroke(colors[i], layers[i][1], layers[i][0]);
            canvas.drawPath(path, paint);
        }
        fill(color, 1);
        canvas.drawCircle((float) ex, (float) ey, selected ? 7 : 4, paint);
        if (selected) {
            for (float[] ring : new float[][]{{12, 0.18f}, {6, 0.45f}, {3, 1}}) {
                stroke(ring[0] == 6 ? INK : color, ring[1], ring[0]);
                canvas.drawRoundRect((float) frame.x() - 3, (float) frame.y() - 3, (float) (frame.x() + frame.w()) + 3,
                        (float) (frame.y() + frame.h()) + 3, 10, 10, paint);
            }
        }
    }

    private void drawDial(Canvas canvas, Point dial, float progress, double now) {
        float x = (float) dial.x(), y = (float) dial.y(), radius = (float) engine.dialRadius();
        fill(PEARL, 1);
        paint.setShader(new RadialGradient(x, y, radius + 30, new int[]{0x55E6F7FF, 0x2235EAD2, 0x0035EAD2}, null, Shader.TileMode.CLAMP));
        canvas.drawCircle(x, y, radius + 30, paint);
        stroke(INK, 0.2f, 3.5f);
        canvas.drawCircle(x, y, radius, paint);
        stroke(PEARL, 0.8f, 1.4f);
        paint.setPathEffect(new DashPathEffect(new float[]{5, 9}, (float) (now * 6 % 14)));
        canvas.drawCircle(x, y, radius, paint);
        fill(0xFF0F1B26, 0.82f);
        canvas.drawCircle(x, y, 50, paint);
        if (progress > 0.01f) {
            stroke(TEAL, 1, 5);
            canvas.drawArc(x - 45, y - 45, x + 45, y + 45, -90, 360 * progress, false, paint);
        }
        fill(Color.WHITE, 1);
        paint.setShader(new RadialGradient(x - 4, y - 6, 30, new int[]{0xFFFFFFFF, 0xFFD5D3EE, 0xFF7F74AD}, null, Shader.TileMode.CLAMP));
        canvas.drawCircle(x, y, 27, paint);
    }

    private void drawPanel(Canvas canvas, Rect area, Point dial, Engine.Frame frame) {
        float width = (float) Math.min(300, area.w() - 32), height = 104;
        float left = (float) dial.x() - width / 2;
        double gap = engine.dialRadius() + 22;
        double above = dial.y() - gap - height, below = dial.y() + gap;
        float top = (float) (hidden(left, above, width, height) < hidden(left, below, width, height) ? above : below);
        fill(0xFF141E2C, 0.93f);
        canvas.drawRoundRect(left, top, left + width, top + height, 18, 18, paint);
        stroke(PEARL, 0.4f, 1);
        canvas.drawRoundRect(left, top, left + width, top + height, 18, 18, paint);

        int selected = frame.ranked().isEmpty() ? -1 : frame.ranked().get(0);
        String title = selected < 0 || selected >= targets.size() ? getContext().getString(R.string.aim) : targets.get(selected).title();
        String status = switch (frame.prompt()) {
            case AIM -> getContext().getString(R.string.slide_to_aim);
            case CLICKED -> getContext().getString(R.string.clicked);
            case CONFIRM -> getContext().getString(R.string.confirm);
            case NONE -> selected < 0 ? getContext().getString(R.string.slide_to_aim) : getContext().getString(R.string.click_in, frame.remaining());
        };
        text.setColor(Color.WHITE);
        text.setFakeBoldText(true);
        text.setTextSize(20);
        float room = width - 40;
        canvas.drawText(TextUtils.ellipsize(title, text, room, TextUtils.TruncateAt.END).toString(), left + 20, top + 34, text);
        text.setFakeBoldText(false);
        text.setTextSize(15);
        canvas.drawText(TextUtils.ellipsize(status, text, room, TextUtils.TruncateAt.END).toString(), left + 20, top + 62, text);
        fill(Color.WHITE, 0.2f);
        canvas.drawRoundRect(left + 20, top + 76, left + width - 20, top + 84, 4, 4, paint);
        if (frame.click() > 0.01) {
            fill(TEAL, 1);
            canvas.drawRoundRect(left + 20, top + 76, left + 20 + room * (float) frame.click(), top + 84, 4, 4, paint);
        }
    }

    private long hidden(double x, double y, double w, double h) {
        return targets.stream().map(Target::frame)
                .filter(f -> f.x() < x + w && f.x() + f.w() > x && f.y() < y + h && f.y() + f.h() > y).count();
    }
}
