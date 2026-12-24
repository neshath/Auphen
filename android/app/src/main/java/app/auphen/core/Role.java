package app.auphen.core;

public enum Role {
    BUTTON(1.0), LINK(0.95), FIELD(0.95), TOGGLE(0.82), CHOICE(0.82), ROW(0.58), TEXT(0.46);

    final double weight;

    Role(double weight) {
        this.weight = weight;
    }
}
