package com.gbos.penstatus;

import android.accessibilityservice.AccessibilityService;
import android.content.Context;
import android.content.Intent;
import android.content.SharedPreferences;
import android.os.Handler;
import android.os.Looper;
import android.os.SystemClock;
import android.view.KeyEvent;
import android.widget.Toast;

/**
 * Shortcuts on the pen buttons. Android maps the Xiaomi pen's two buttons (BTN_STYLUS / BTN_STYLUS2, Generic.kl) to
 * KEYCODE_STYLUS_BUTTON_PRIMARY / SECONDARY; the Device helper's accessibility service (LinuxKeyboard, with
 * flagRequestFilterKeyEvents) sees them before any app and runs the action chosen in Settings for tablet > Pen:
 * one for a press and one for a long press of each button. "App default" leaves the button to the app (e.g. right
 * click); a button is only taken from the app when one of its two gestures has a shortcut.
 */
final class PenButtons {
    static final String[] ACTIONS = {"magic", "circle", "gemini", "shot", "note", "back", "default", "none"};
    static final String PRIMARY = "primary", SECONDARY = "secondary", PRESS = "press", HOLD = "hold";
    private static final long HOLD_MS = 800;   // measured: short presses 0.3-0.55 s, long ones 2.5 s

    /** Called with (button, gesture) for every recognised gesture: Settings > Pen shows it live. */
    interface Listener { void gesture(String button, String gesture, String action); }
    static Listener listener;

    private static final Handler h = new Handler(Looper.getMainLooper());
    private static String downButton;
    private static boolean holdFired;
    private static Runnable holdTask;

    static SharedPreferences prefs(Context c) { return c.getSharedPreferences("pen", Context.MODE_PRIVATE); }

    static boolean enabled(Context c) { return prefs(c).getBoolean("enabled", true); }

    static String action(Context c, String button, String gesture) {
        String def = button.equals(PRIMARY) ? (gesture.equals(PRESS) ? "magic" : "circle")
                : (gesture.equals(PRESS) ? "default" : "shot");
        return prefs(c).getString(button + "_" + gesture, def);
    }

    static void setAction(Context c, String button, String gesture, String action) {
        prefs(c).edit().putString(button + "_" + gesture, action).apply();
    }

    private static boolean passThrough(String a) { return a.equals("default"); }

    private static boolean fromPen(KeyEvent e) {
        android.view.InputDevice d = android.view.InputDevice.getDevice(e.getDeviceId());
        return d != null && d.getName() != null && d.getName().contains("Smart Pen");
    }

    /** From AccessibilityService.onKeyEvent: true = consumed (the app doesn't see the button). */
    static boolean onKey(AccessibilityService s, KeyEvent e) {
        int k = e.getKeyCode();
        String b0 = k == KeyEvent.KEYCODE_STYLUS_BUTTON_PRIMARY ? PRIMARY
                : k == KeyEvent.KEYCODE_STYLUS_BUTTON_SECONDARY ? SECONDARY : null;
        // Xiaomi Smart Pen: the buttons go over Bluetooth as a keyboard ("Xiaomi Smart Pen Keyboard"): Page down =
        // the one near the tip, Page up = the one farther away. Only from the pen: real keyboards keep their keys.
        if (b0 == null && (k == KeyEvent.KEYCODE_PAGE_DOWN || k == KeyEvent.KEYCODE_PAGE_UP) && fromPen(e))
            b0 = k == KeyEvent.KEYCODE_PAGE_DOWN ? PRIMARY : SECONDARY;
        if (b0 == null) return false;
        final String button = b0;
        android.util.Log.d("GbosPen", button + " " + (e.getAction() == KeyEvent.ACTION_DOWN ? "down" : "up"));
        boolean test = listener != null;
        if (!test && !enabled(s)) return false;
        String press = action(s, button, PRESS), hold = action(s, button, HOLD);
        if (!test && passThrough(press) && passThrough(hold)) return false;
        if (e.getAction() == KeyEvent.ACTION_DOWN) {
            if (e.getRepeatCount() > 0) return true;
            downButton = button;
            holdFired = false;
            if (holdTask != null) h.removeCallbacks(holdTask);
            holdTask = () -> {
                if (!button.equals(downButton)) return;
                holdFired = true;
                fire(s, button, HOLD, hold);
            };
            h.postDelayed(holdTask, HOLD_MS);
            return true;
        }
        if (e.getAction() == KeyEvent.ACTION_UP) {
            if (holdTask != null) h.removeCallbacks(holdTask);
            if (button.equals(downButton) && !holdFired
                    && SystemClock.uptimeMillis() - e.getDownTime() < HOLD_MS + 200) fire(s, button, PRESS, press);
            downButton = null;
            return true;
        }
        return true;
    }

    private static void fire(AccessibilityService s, String button, String gesture, String action) {
        android.util.Log.d("GbosPen", button + " " + gesture + " -> " + action + (listener != null ? " (test)" : ""));
        if (listener != null) { listener.gesture(button, gesture, action); return; }   // test area open
        run(s, action);
    }

    static void run(AccessibilityService s, String action) {
        try {
            switch (action) {
                case "magic": magicPointer(s); break;
                case "circle": if (!circleToSearch(s)) magicPointer(s); break;
                case "gemini": {
                    Intent g = s.getPackageManager().getLaunchIntentForPackage("com.google.android.apps.bard");
                    s.startActivity((g != null ? g : new Intent(Intent.ACTION_ASSIST)).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK));
                    break;
                }
                case "shot": s.performGlobalAction(AccessibilityService.GLOBAL_ACTION_TAKE_SCREENSHOT); break;
                case "note":
                    try {
                        s.startActivity(new Intent("android.intent.action.CREATE_NOTE").addFlags(Intent.FLAG_ACTIVITY_NEW_TASK));
                    } catch (Exception e) {
                        Intent keep = s.getPackageManager().getLaunchIntentForPackage("com.google.android.keep");
                        if (keep != null) s.startActivity(keep.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK));
                    }
                    break;
                case "back": s.performGlobalAction(AccessibilityService.GLOBAL_ACTION_BACK); break;
                default: break;
            }
        } catch (Exception e) {
            Toast.makeText(s, s.getString(R.string.pen_action_failed), Toast.LENGTH_SHORT).show();
        }
    }

    /** Googlebook's Magic Pointer ("point to ask Gemini"). */
    static void magicPointer(Context c) {
        c.startActivity(new Intent("com.google.android.desktop.gpointer.app.main.LAUNCH_MAGIC_POINTER")
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK));
    }

    /**
     * Circle to Search through ContextualSearchManager (system API, ACCESS_CONTEXTUAL_SEARCH: privileged, granted in
     * privapp-permissions-gbos.xml). Reflection: the class is not in the public SDK.
     */
    static boolean circleToSearch(Context c) {
        // the call is one-way: without the permission it fails silently in system_server, so check first
        if (c.checkSelfPermission("android.permission.ACCESS_CONTEXTUAL_SEARCH")
                != android.content.pm.PackageManager.PERMISSION_GRANTED) return false;
        try {
            Object m = c.getSystemService("contextual_search");
            if (m == null) return false;
            Class<?> k = m.getClass();
            int entry = 2;
            for (String f : new String[] {"ENTRYPOINT_LONG_PRESS_META", "ENTRYPOINT_LONG_PRESS_HOME",
                    "ENTRYPOINT_LONG_PRESS_NAV_HANDLE"}) {
                try { entry = k.getField(f).getInt(null); break; } catch (NoSuchFieldException ignored) { }
            }
            k.getMethod("startContextualSearch", int.class).invoke(m, entry);
            return true;
        } catch (Throwable t) {
            android.util.Log.w("GbosPen", "Circle to Search not available", t);
            return false;
        }
    }
}
