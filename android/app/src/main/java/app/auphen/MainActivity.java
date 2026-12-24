package app.auphen;

import android.accessibilityservice.AccessibilityServiceInfo;
import android.app.Activity;
import android.content.Intent;
import android.os.Bundle;
import android.view.View;
import android.view.accessibility.AccessibilityManager;
import android.widget.AdapterView;
import android.widget.Spinner;
import android.widget.Switch;
import android.widget.TextView;

/** Explains Auphen, opens the permission screen and holds the settings. */
public final class MainActivity extends Activity {
    @Override
    protected void onCreate(Bundle state) {
        super.onCreate(state);
        setContentView(R.layout.main);
        findViewById(R.id.enable).setOnClickListener(view ->
                startActivity(new Intent(android.provider.Settings.ACTION_ACCESSIBILITY_SETTINGS)));
        choice(R.id.mobility, Settings.MOBILITY);
        choice(R.id.shake, Settings.SHAKE);
        option(R.id.adapt, Settings.ADAPT);
        option(R.id.confirm, Settings.CONFIRM);
    }

    @Override
    protected void onResume() {
        super.onResume();
        AccessibilityManager manager = getSystemService(AccessibilityManager.class);
        boolean on = manager.getEnabledAccessibilityServiceList(AccessibilityServiceInfo.FEEDBACK_ALL_MASK).stream()
                .anyMatch(service -> service.getResolveInfo().serviceInfo.packageName.equals(getPackageName()));
        TextView status = findViewById(R.id.status);
        status.setText(on ? R.string.status_on : R.string.status_off);
    }

    private void choice(int id, String key) {
        Spinner spinner = findViewById(id);
        spinner.setSelection(Settings.store(this).getInt(key, 1));
        spinner.setOnItemSelectedListener(new AdapterView.OnItemSelectedListener() {
            @Override
            public void onItemSelected(AdapterView<?> parent, View view, int position, long row) {
                Settings.store(MainActivity.this).edit().putInt(key, position).apply();
            }

            @Override
            public void onNothingSelected(AdapterView<?> parent) {
            }
        });
    }

    private void option(int id, String key) {
        Switch option = findViewById(id);
        option.setChecked(Settings.store(this).getBoolean(key, true));
        option.setOnCheckedChangeListener((view, checked) -> Settings.store(this).edit().putBoolean(key, checked).apply());
    }
}
