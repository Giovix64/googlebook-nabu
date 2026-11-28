package com.gbos.penstatus;

import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;

public class BootReceiver extends BroadcastReceiver {
    @Override
    public void onReceive(Context c, Intent i) {
        Rotation.restore(c);
        c.startForegroundService(new Intent(c, PenService.class));
    }
}
