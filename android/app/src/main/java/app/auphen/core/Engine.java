package app.auphen.core;

import java.util.List;

/**
 * The whole interaction as a state machine: aim in a direction from the dial, lock on, then hold for a timed click.
 *
 * <p>This follows {@code desktop/core/src/engine.rs}. Call {@link #update} about 30 times a second while open.
 */
public final class Engine {
    private static final double COOLDOWN = 0.55;

    public record Config(int mobility, int shake, boolean adaptToTremor, boolean confirmRisky, int maximumTargets) {
        public static final Config DEFAULT = new Config(1, 1, true, true, 24);
    }

    public enum Prompt {NONE, AIM, CLICKED, CONFIRM}

    /** What to draw and what to click. The first ranked index is selected. {@code activate} is -1 for nothing. */
    public record Frame(List<Integer> ranked, double lock, double click, double remaining, Prompt prompt, int activate) {
        public static final Frame EMPTY = new Frame(List.of(), 0, 0, 0, Prompt.NONE, -1);
    }

    private final Config config;
    private final Safety.Confirmation confirmation = new Safety.Confirmation();
    private final Safety.Tremor tremor = new Safety.Tremor();
    private Rect screen;
    private Point smoothed;
    private Target.Key pointed;
    private Target.Key dwell;
    private double dwellSince;
    private double cooldownUntil;
    private Point rearmAnchor;

    public Engine(Config config) {
        this.config = config;
    }

    public boolean isOpen() {
        return screen != null;
    }

    public Tuning tuning() {
        return Tuning.of(config.mobility(), Math.max(config.shake(), config.adaptToTremor() ? tremor.level() : 0));
    }

    /** The area where aiming goes by direction. Smaller on a phone, so it does not cover the buttons nearby. */
    public double dialRadius() {
        double room = screen == null ? Double.MAX_VALUE : 0.2 * Math.min(screen.w(), screen.h());
        return Math.min(tuning().controlRadius(), room);
    }

    /** Shows the dial. Nothing is clicked until the pointer moves. */
    public void open(Rect screen, Point pointer) {
        this.screen = screen;
        smoothed = null;
        pointed = null;
        dwell = null;
        cooldownUntil = Double.NEGATIVE_INFINITY;
        confirmation.reset();
        rearmAnchor = pointer;
    }

    public void close() {
        screen = null;
        dwell = null;
    }

    /** The finger left the screen. */
    public void lifted() {
        smoothed = null;
        dwell = null;
        tremor.pause();
    }

    public Frame update(Point pointer, List<Target> targets, double now) {
        if (screen == null) {
            return Frame.EMPTY;
        }
        tremor.process(pointer, now);
        confirmation.expire(now);
        Tuning tuning = tuning();
        Point intent = smooth(pointer, tuning);
        List<Integer> ranked = rank(targets, intent, tuning);

        if (rearmAnchor != null && rearmAnchor.distance(intent) >= tuning.rearmDistance()) {
            rearmAnchor = null;
        }
        if (now < cooldownUntil) {
            return waiting(ranked, tuning, Prompt.CLICKED);
        }
        if (rearmAnchor != null) {
            return waiting(ranked, tuning, confirmation.isWaiting() ? Prompt.CONFIRM : Prompt.AIM);
        }
        if (ranked.isEmpty()) {
            return waiting(ranked, tuning, confirmation.isWaiting() ? Prompt.CONFIRM : Prompt.NONE);
        }

        int best = ranked.get(0);
        Target.Key key = targets.get(best).key();
        if (!key.equals(dwell)) {
            dwell = key;
            dwellSince = now;
        }
        double elapsed = now - dwellSince;
        int activate = -1;
        Prompt prompt = Prompt.NONE;
        if (elapsed >= tuning.clickDelay()) {
            dwell = null;
            activate = request(best, targets, intent, now);
            prompt = activate < 0 ? Prompt.CONFIRM : Prompt.CLICKED;
        }
        return new Frame(ranked, Math.min(1, elapsed / tuning.latchDelay()), Math.min(1, elapsed / tuning.clickDelay()),
                Math.max(0, tuning.clickDelay() - elapsed), prompt, activate);
    }

    /** A mouse click. Near the dial it takes the selected target, elsewhere the one under the pointer. */
    public int click(Point pointer, List<Target> targets, double now) {
        if (screen == null) {
            return -1;
        }
        Tuning tuning = tuning();
        int index;
        if (pointer.distance(screen.center()) <= dialRadius()) {
            List<Integer> ranked = rank(targets, pointer, tuning);
            index = ranked.isEmpty() ? -1 : ranked.get(0);
        } else {
            index = Selector.pointed(targets, pointer, -1);
        }
        return index < 0 ? -1 : request(index, targets, pointer, now);
    }

    /** Call after the target was really activated, with where the pointer ended up. */
    public void activated(Point pointer, double now) {
        smoothed = null;
        dwell = null;
        cooldownUntil = now + COOLDOWN;
        rearmAnchor = pointer;
    }

    private Frame waiting(List<Integer> ranked, Tuning tuning, Prompt prompt) {
        dwell = null;
        return new Frame(ranked, 0, 0, tuning.clickDelay(), prompt, -1);
    }

    private int request(int index, List<Target> targets, Point pointer, double now) {
        dwell = null;
        // Block a second click until the pointer has clearly moved.
        rearmAnchor = pointer;
        boolean allowed = !config.confirmRisky() || confirmation.shouldActivate(targets.get(index).title(), now);
        return allowed ? index : -1;
    }

    private Point smooth(Point pointer, Tuning tuning) {
        if (pointer.distance(screen.center()) < tuning.deadZone()) {
            smoothed = null;
            return screen.center();
        }
        double a = tuning.smoothing();
        smoothed = smoothed == null ? pointer : new Point(
                smoothed.x() + (pointer.x() - smoothed.x()) * a,
                smoothed.y() + (pointer.y() - smoothed.y()) * a);
        return smoothed;
    }

    private List<Integer> rank(List<Target> targets, Point intent, Tuning tuning) {
        List<Integer> ranked = Selector.byDirection(targets, screen, intent, tuning);
        int under = -1;
        if (intent.distance(screen.center()) > dialRadius()) {
            int current = -1;
            for (int i = 0; i < targets.size() && pointed != null; i++) {
                if (targets.get(i).key().equals(pointed)) {
                    current = i;
                    break;
                }
            }
            under = Selector.pointed(targets, intent, current);
        }
        pointed = under < 0 ? null : targets.get(under).key();
        if (under >= 0) {
            // Away from the dial, the control under the pointer wins.
            ranked.remove(Integer.valueOf(under));
            ranked.add(0, under);
        }
        int limit = Math.max(1, Math.min(tuning.maximumTargets(), config.maximumTargets()));
        return ranked.size() > limit ? ranked.subList(0, limit) : ranked;
    }
}
