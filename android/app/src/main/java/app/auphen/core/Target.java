package app.auphen.core;

/** A real control on screen. */
public record Target(Role role, String title, Rect frame) {
    record Key(Role role, String title, long x, long y) {
    }

    /** Identifies the control between scans. */
    Key key() {
        Point c = frame.center();
        return new Key(role, title, Math.round(c.x()), Math.round(c.y()));
    }
}
