package com.gbos.penstatus;

import android.content.Context;
import android.provider.Settings;

/** Manual rotation (no accelerometer yet): set, cycle, remember and restore at boot. */
final class Rotation {
    private static final String PREFS = "rotation", KEY = "user_rotation";

    static int get(Context c) {
        return Settings.System.getInt(c.getContentResolver(), Settings.System.USER_ROTATION, 0);
    }

    static boolean set(Context c, int r) {
        if (!Settings.System.canWrite(c)) return false;
        Settings.System.putInt(c.getContentResolver(), Settings.System.ACCELEROMETER_ROTATION, 0);
        Settings.System.putInt(c.getContentResolver(), Settings.System.USER_ROTATION, r & 3);
        c.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit().putInt(KEY, r & 3).apply();
        return true;
    }

    static int next(Context c) {
        int r = (get(c) + 1) & 3;
        set(c, r);
        return r;
    }

    static void restore(Context c) {
        int r = c.getSharedPreferences(PREFS, Context.MODE_PRIVATE).getInt(KEY, -1);
        if (r >= 0) set(c, r);
    }

    static String name(int r) {
        switch (r & 3) {
            case 0: return "Portrait";
            case 1: return "Landscape";
            case 2: return "Portrait (flipped)";
            default: return "Landscape (flipped)";
        }
    }
}
