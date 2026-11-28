package com.gbos.penstatus;

import android.app.Activity;
import android.content.Intent;
import android.os.Bundle;

/** Starts the pen monitor and closes (also handy after a manual install). */
public class StartActivity extends Activity {
    @Override
    protected void onCreate(Bundle b) {
        super.onCreate(b);
        startForegroundService(new Intent(this, PenService.class));
        finish();
    }
}
