package com.gbos.penstatus;

import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;

public class BootReceiver extends BroadcastReceiver {
    @Override
    public void onReceive(Context c, Intent i) {
        if (SetupActivity.isProvisioned(c)) SetupActivity.disableSelf(c);   // setup already done: HOME = launcher
        Rotation.restore(c);
        c.startForegroundService(new Intent(c, PenService.class));
    }
}
