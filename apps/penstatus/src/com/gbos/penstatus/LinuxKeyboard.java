package com.gbos.penstatus;

import android.accessibilityservice.AccessibilityService;
import android.content.ComponentName;
import android.content.Context;
import android.content.SharedPreferences;
import android.graphics.PixelFormat;
import android.graphics.drawable.GradientDrawable;
import android.provider.Settings;
import android.view.Gravity;
import android.view.MotionEvent;
import android.view.View;
import android.view.WindowManager;
import android.view.accessibility.AccessibilityEvent;
import android.widget.ImageView;

/**
 * Pulsante tastiera sopra le app Linux. La finestra delle app Linux (Termux:X11) apre e chiude la tastiera di
 * Android con il tasto Indietro, che in modalità desktop non c'è: questo servizio di accessibilità mostra un pulsante
 * rotondo (trascinabile, posizione ricordata) solo quando Termux:X11 è in primo piano e al tocco manda Indietro.
 * Legge solo il pacchetto della finestra in primo piano (typeWindowStateChanged), nessun contenuto.
 * Acceso dal Device helper con WRITE_SECURE_SETTINGS (enable()) quando si avvia un'app Linux.
 */
public class LinuxKeyboard extends AccessibilityService {
    static final String X11 = "com.termux.x11";
    private WindowManager wm;
    private ImageView btn;
    private WindowManager.LayoutParams lp;
    private boolean shown;

    /** Accende il servizio (una volta): aggiunto agli enabled_accessibility_services dell'utente. */
    static void enable(Context c) {
        try {
            String me = new ComponentName(c, LinuxKeyboard.class).flattenToString();
            String cur = Settings.Secure.getString(c.getContentResolver(), Settings.Secure.ENABLED_ACCESSIBILITY_SERVICES);
            if (cur != null && cur.contains(me)) return;
            Settings.Secure.putString(c.getContentResolver(), Settings.Secure.ENABLED_ACCESSIBILITY_SERVICES,
                    cur == null || cur.isEmpty() ? me : cur + ":" + me);
            Settings.Secure.putInt(c.getContentResolver(), Settings.Secure.ACCESSIBILITY_ENABLED, 1);
        } catch (Exception ignored) { }
    }

    @Override
    protected void onServiceConnected() {
        wm = getSystemService(WindowManager.class);
        float d = getResources().getDisplayMetrics().density;
        int size = Math.round(56 * d);
        btn = new ImageView(this);
        btn.setImageResource(R.drawable.ic_keyboard);
        btn.setContentDescription(getString(R.string.linux_kbd_button));
        int pad = Math.round(15 * d);
        btn.setPadding(pad, pad, pad, pad);
        GradientDrawable bg = new GradientDrawable();
        bg.setShape(GradientDrawable.OVAL);
        bg.setColor(0xE6303134);
        bg.setStroke(Math.round(1 * d), 0x33FFFFFF);
        btn.setBackground(bg);
        btn.setElevation(6 * d);
        lp = new WindowManager.LayoutParams(size, size, WindowManager.LayoutParams.TYPE_ACCESSIBILITY_OVERLAY,
                WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE | WindowManager.LayoutParams.FLAG_LAYOUT_NO_LIMITS,
                PixelFormat.TRANSLUCENT);
        lp.gravity = Gravity.BOTTOM | Gravity.END;
        SharedPreferences p = getSharedPreferences("linux_kbd", 0);
        lp.x = p.getInt("x", Math.round(24 * d));
        lp.y = p.getInt("y", Math.round(96 * d));
        btn.setOnTouchListener(new View.OnTouchListener() {
            float sx, sy; int ox, oy; boolean moved;
            @Override
            public boolean onTouch(View v, MotionEvent e) {
                switch (e.getActionMasked()) {
                    case MotionEvent.ACTION_DOWN:
                        sx = e.getRawX(); sy = e.getRawY(); ox = lp.x; oy = lp.y; moved = false;
                        v.animate().scaleX(0.92f).scaleY(0.92f).setDuration(80).start();
                        return true;
                    case MotionEvent.ACTION_MOVE:
                        float dx = e.getRawX() - sx, dy = e.getRawY() - sy;
                        if (!moved && Math.hypot(dx, dy) < 12 * d) return true;
                        moved = true;
                        lp.x = Math.max(0, ox - Math.round(dx));   // gravità in basso a destra: assi invertiti
                        lp.y = Math.max(0, oy - Math.round(dy));
                        wm.updateViewLayout(btn, lp);
                        return true;
                    case MotionEvent.ACTION_UP:
                    case MotionEvent.ACTION_CANCEL:
                        v.animate().scaleX(1f).scaleY(1f).setDuration(120).start();
                        if (moved) p.edit().putInt("x", lp.x).putInt("y", lp.y).apply();
                        else if (e.getActionMasked() == MotionEvent.ACTION_UP) performGlobalAction(GLOBAL_ACTION_BACK);
                        return true;
                }
                return false;
            }
        });
    }

    @Override
    public void onAccessibilityEvent(AccessibilityEvent e) {
        if (e.getEventType() != AccessibilityEvent.TYPE_WINDOW_STATE_CHANGED || e.getPackageName() == null) return;
        String pkg = e.getPackageName().toString();
        if (pkg.equals(X11)) show(true);
        else if (!isIme(pkg) && !pkg.equals("com.android.systemui") && !pkg.equals(getPackageName())) show(false);
    }

    private boolean isIme(String pkg) {
        String ime = Settings.Secure.getString(getContentResolver(), Settings.Secure.DEFAULT_INPUT_METHOD);
        return ime != null && ime.startsWith(pkg + "/");
    }

    private void show(boolean on) {
        if (btn == null || on == shown) return;
        try {
            if (on) {
                btn.setAlpha(0f);
                wm.addView(btn, lp);
                btn.animate().alpha(1f).setDuration(150).start();
            } else wm.removeView(btn);
            shown = on;
        } catch (Exception ignored) { }
    }

    @Override public void onInterrupt() { }

    /** Pen buttons: shortcuts of Settings for tablet > Pen (PenButtons). */
    @Override protected boolean onKeyEvent(android.view.KeyEvent e) { return PenButtons.onKey(this, e); }

    @Override
    public void onDestroy() { show(false); super.onDestroy(); }
}
