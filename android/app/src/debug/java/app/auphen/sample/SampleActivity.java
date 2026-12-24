package app.auphen.sample;

import android.app.Activity;
import android.os.Bundle;
import android.util.Log;
import android.view.Gravity;
import android.widget.Button;
import android.widget.LinearLayout;
import android.widget.Space;

/** Known buttons that write every press to the log. */
public final class SampleActivity extends Activity {
    @Override
    protected void onCreate(Bundle state) {
        super.onCreate(state);
        LinearLayout page = new LinearLayout(this);
        page.setOrientation(LinearLayout.VERTICAL);
        page.setFitsSystemWindows(true);
        page.addView(row("Back", "Save", "Share"));
        page.addView(new Space(this), new LinearLayout.LayoutParams(1, 0, 1));
        page.addView(row("Delete", "Close", "Next"));
        setContentView(page);
    }

    private LinearLayout row(String... titles) {
        LinearLayout row = new LinearLayout(this);
        row.setGravity(Gravity.CENTER);
        for (String title : titles) {
            Button button = new Button(this);
            button.setText(title);
            button.setAllCaps(false);
            button.setOnClickListener(view -> Log.i("AuphenSample", "pressed " + title));
            row.addView(button, new LinearLayout.LayoutParams(0, -2, 1));
        }
        return row;
    }
}
