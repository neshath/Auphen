package app.auphen.core;

public record Rect(double x, double y, double w, double h) {
    public Point center() {
        return new Point(x + w / 2, y + h / 2);
    }

    double area() {
        return w * h;
    }

    boolean contains(Point p) {
        return p.x() >= x && p.x() < x + w && p.y() >= y && p.y() < y + h;
    }

    /** Distance to the nearest edge, or zero inside. */
    double edgeDistance(Point p) {
        double dx = Math.max(Math.max(x - p.x(), 0), p.x() - (x + w));
        double dy = Math.max(Math.max(y - p.y(), 0), p.y() - (y + h));
        return Math.hypot(dx, dy);
    }
}
