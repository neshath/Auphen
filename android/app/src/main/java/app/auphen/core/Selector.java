package app.auphen.core;

import java.util.ArrayList;
import java.util.List;

final class Selector {
    private static final double CAPTURE_DISTANCE = 24;
    private static final double SWITCH_MARGIN = 14;
    private static final double HORIZON = 0.18;

    private Selector() {
    }

    /** Targets in the aimed direction, best match first. */
    static List<Integer> byDirection(List<Target> targets, Rect screen, Point intent, Tuning tuning) {
        Point origin = screen.center();
        double vx = intent.x() - origin.x(), vy = intent.y() - origin.y();
        double length = Math.hypot(vx, vy);
        List<Integer> ranked = new ArrayList<>();
        if (length < tuning.deadZone()) {
            return ranked;
        }
        double ux = vx / length, uy = vy / length;
        double minimum = Math.cos(tuning.arc() / 2);
        double reach = Math.hypot(screen.w(), screen.h());
        Point predicted = new Point(intent.x() + vx * HORIZON, intent.y() + vy * HORIZON);
        double stability = length < 120 ? 0.95 : 0.65;
        double[] scores = new double[targets.size()];
        for (int i = 0; i < targets.size(); i++) {
            Target target = targets.get(i);
            Point center = target.frame().center();
            double tx = center.x() - origin.x(), ty = center.y() - origin.y();
            double away = Math.hypot(tx, ty);
            double alignment = away <= 1 ? -1 : (tx * ux + ty * uy) / away;
            if (away <= 1 || alignment < minimum) {
                continue;
            }
            double distance = predicted.distance(center);
            double role = target.role().weight;
            double confidence = Math.min(1, 0.45 * stability + 0.30 / (1 + distance / 250) + 0.15 * role);
            double score = 0.40 * Math.max(0, 1 - distance / reach) + 0.18 * (alignment + 1) / 2 + 0.16 * role
                    + 0.10 * geometry(target.frame()) + 0.10 * confidence;
            scores[i] = alignment + 0.18 * score;
            ranked.add(i);
        }
        ranked.sort((a, b) -> scores[a] == scores[b] ? a - b : Double.compare(scores[b], scores[a]));
        return ranked;
    }

    private static double geometry(Rect frame) {
        double area = frame.area(), ideal = 8000;
        if (area <= 0) {
            return 0;
        }
        double aspect = Math.max(frame.w() / Math.max(frame.h(), 1), frame.h() / Math.max(frame.w(), 1));
        double penalty = Math.max(0, Math.min(0.45, (aspect - 1) / 12));
        return Math.max(0.05, Math.min(area, ideal) / Math.max(area, ideal) - penalty - (area > 180_000 ? 0.45 : 0));
    }

    /**
     * The control under or right beside the pointer, or -1. The current one stays selected unless another is
     * clearly closer, so a small shake does not switch.
     */
    static int pointed(List<Target> targets, Point pointer, int current) {
        int best = -1;
        double bestDistance = 0;
        for (int i = 0; i < targets.size(); i++) {
            double distance = targets.get(i).frame().edgeDistance(pointer);
            if (distance > CAPTURE_DISTANCE) {
                continue;
            }
            // On a tie, such as a button inside a row, prefer the smaller one.
            boolean closer = best < 0 || distance < bestDistance
                    || (distance == bestDistance && targets.get(i).frame().area() < targets.get(best).frame().area());
            if (closer) {
                best = i;
                bestDistance = distance;
            }
        }
        if (best < 0 || current < 0 || current == best) {
            return best;
        }
        Rect held = targets.get(current).frame();
        double heldDistance = held.edgeDistance(pointer);
        boolean nested = held.contains(targets.get(best).frame().center());
        return !nested && heldDistance <= CAPTURE_DISTANCE && heldDistance - bestDistance < SWITCH_MARGIN ? current : best;
    }
}
