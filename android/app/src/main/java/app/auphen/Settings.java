package app.auphen;

import android.content.Context;
import android.content.SharedPreferences;
import app.auphen.core.Engine;

/** Choices saved on this device. Nothing leaves it. */
final class Settings {
    static final String MOBILITY = "mobility", SHAKE = "shake", ADAPT = "adapt_to_tremor", CONFIRM = "confirm_risky";

    private Settings() {
    }

    static SharedPreferences store(Context context) {
        return context.getSharedPreferences("auphen", Context.MODE_PRIVATE);
    }

    static Engine.Config load(Context context) {
        SharedPreferences store = store(context);
        return new Engine.Config(store.getInt(MOBILITY, 1), store.getInt(SHAKE, 1), store.getBoolean(ADAPT, true),
                store.getBoolean(CONFIRM, true), 24);
    }
}
