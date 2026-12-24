package app.auphen.core;

/**
 * How much help a person gets. Both levels go from 0 to 3.
 *
 * <p>Mobility: 0 full hand, 1 one hand, 2 thumb, 3 elbow or shoulder. Shake: 0 steady to 3 strong tremor.
 */
public record Tuning(double deadZone, double controlRadius, double arc, int maximumTargets, double latchDelay,
                     double clickDelay, double smoothing, double rearmDistance) {

    public static Tuning of(int mobility, int shake) {
        int m = Math.max(0, Math.min(3, mobility));
        int j = Math.max(0, Math.min(3, shake));
        return new Tuning(
                new double[]{3, 4, 6, 9}[m] + 1.5 * j,
                new double[]{96, 112, 136, 164}[m] + 10 * j,
                Math.toRadians(Math.min(178, new double[]{90, 105, 125, 150}[m] + 10 * j)),
                Math.max(8, new int[]{36, 30, 22, 14}[m] - 3 * j),
                new double[]{0.75, 0.90, 1.05, 1.25}[m] + 0.18 * j,
                new double[]{1.15, 1.35, 1.65, 2.00}[m] + 0.28 * j,
                new double[]{1.0, 0.64, 0.40, 0.24}[j],
                12 + 7 * j);
    }
}
