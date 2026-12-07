package com.gbos.penstatus;

import android.app.Activity;
import android.content.Intent;
import android.content.res.ColorStateList;
import android.graphics.Canvas;
import android.graphics.Paint;
import android.graphics.RectF;
import android.os.BatteryManager;
import android.os.Bundle;
import android.provider.Settings;
import android.util.DisplayMetrics;
import android.view.Gravity;
import android.view.View;
import android.widget.FrameLayout;
import android.widget.GridLayout;
import android.widget.HorizontalScrollView;
import android.widget.ImageView;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.TextView;
import android.widget.Toast;
import java.io.File;
import java.io.FileOutputStream;

/**
 * "Settings for tablet" (tile on the Settings home page), Googlebook OS expressive style: side navigation, a hero card
 * with the tablet and pen batteries, one section at a time. Display size and refresh rate, battery (power mode, light
 * standby), pen buttons (PenButtons), cover and sensors, microphone check, Linux, system.
 * Applying is done by the vendor service gbos-ota from request files in files/ota (density, refresh, power_mode,
 * light_standby, lid, autorotate, autobrightness, linux_cmd, reboot_now); lid_behavior is Settings.Global.
 */
public class TabletSettingsActivity extends Activity {
    private static final int MIN_DPI = 180, MAX_DPI = 340, STEP = 10;
    private static final String[] SECTIONS = {"display", "battery", "pen", "cover", "mic", "linux", "system"};
    private Ui u;
    private int physical, current, chosen;
    private String section = "display";
    private LinearLayout nav, content;
    private ScrollView contentScroll;
    private PenArt penArt;
    private TextView penLive;

    @Override
    protected void onCreate(Bundle b) {
        super.onCreate(b);
        u = new Ui(this);
        Ui.window(this);
        DisplayMetrics dm = getResources().getDisplayMetrics();
        current = dm.densityDpi;
        physical = readPhysicalDensity(current);
        chosen = current;
        String want = getIntent().getStringExtra("section");
        if (b != null) want = b.getString("section", want);
        if (want != null) section = want;
        setContentView(build());
    }

    @Override protected void onSaveInstanceState(Bundle b) { super.onSaveInstanceState(b); b.putString("section", section); }

    @Override protected void onResume() { super.onResume(); LinuxKeyboard.enable(this); listenPen(); }

    @Override protected void onPause() { super.onPause(); PenButtons.listener = null; }

    /** In desktop mode a window stays resumed when another one has the focus: test mode only while focused. */
    @Override public void onWindowFocusChanged(boolean focus) {
        super.onWindowFocusChanged(focus);
        if (focus) listenPen(); else PenButtons.listener = null;
    }

    private void listenPen() {
        PenButtons.listener = !section.equals("pen") || !hasWindowFocus() ? null : (button, gesture, action) -> runOnUiThread(() -> {
            if (penArt != null) penArt.flash(button);
            if (penLive != null) {
                penLive.setText(buttonName(button) + " · " + gestureName(gesture) + "  →  " + actionName(action));
                penLive.setTextColor(Ui.BLUE);
                u.springIn(penLive, 0);
            }
        });
    }

    // ---------------------------------------------------------------- frame
    private View build() {
        boolean wide = getResources().getConfiguration().screenWidthDp >= 840;
        LinearLayout root = new LinearLayout(this);
        root.setOrientation(wide ? LinearLayout.HORIZONTAL : LinearLayout.VERTICAL);
        root.setBackgroundColor(Ui.BG);

        nav = new LinearLayout(this);
        nav.setOrientation(wide ? LinearLayout.VERTICAL : LinearLayout.HORIZONTAL);
        if (wide) {
            nav.setPadding(u.dp(24), u.dp(36), u.dp(12), u.dp(24));
            TextView title = u.text(u.t("Settings for tablet", "Settings for tablet"), 30, Ui.TEXT, 620);
            title.setPadding(u.dp(16), 0, 0, u.dp(22));
            nav.addView(title);
        } else nav.setPadding(u.dp(16), u.dp(16), u.dp(16), u.dp(4));
        for (String s : SECTIONS) nav.addView(navItem(s, wide));
        if (wide) {
            ScrollView ns = u.scroll(nav);
            root.addView(ns, new LinearLayout.LayoutParams(u.dp(290), -1));
        } else {
            HorizontalScrollView hs = new HorizontalScrollView(this);
            hs.setHorizontalScrollBarEnabled(false);
            hs.addView(nav);
            root.addView(hs, new LinearLayout.LayoutParams(-1, -2));
        }

        content = u.column();
        content.setPadding(u.dp(wide ? 20 : 24), u.dp(wide ? 36 : 12), u.dp(48), u.dp(48));
        contentScroll = u.scroll(content);
        root.addView(contentScroll, new LinearLayout.LayoutParams(wide ? 0 : -1, wide ? -1 : 0, 1));
        showSection(section, false);
        return root;
    }

    private View navItem(String s, boolean wide) {
        boolean on = s.equals(section);
        LinearLayout r = u.rowLayout();
        r.setPadding(u.dp(14), 0, u.dp(wide ? 18 : 20), 0);
        ImageView ic = u.badge(sectionIcon(s), on ? Ui.BLUE : Ui.S2, on ? Ui.ON_BLUE : Ui.TEXT2, 36);
        r.addView(ic, new LinearLayout.LayoutParams(u.dp(36), u.dp(36)));
        TextView t = u.text(sectionName(s), 18, on ? Ui.ON_BLUE_C : Ui.TEXT2, on ? 640 : 500);
        LinearLayout.LayoutParams tp = new LinearLayout.LayoutParams(-2, -2);
        tp.leftMargin = u.dp(14);
        r.addView(t, tp);
        r.setBackground(u.ripple(u.round(on ? Ui.BLUE_C : 0x00000000, 30), 0x22A8C7FA));
        r.setClickable(true);
        r.setOnClickListener(v -> { if (!s.equals(section)) { section = s; refreshNav(); showSection(s, true); } });
        r.setTag(s);
        LinearLayout.LayoutParams p = new LinearLayout.LayoutParams(wide ? -1 : -2, u.dp(60));
        p.topMargin = wide ? u.dp(4) : 0;
        p.rightMargin = wide ? 0 : u.dp(6);
        r.setLayoutParams(p);
        return r;
    }

    private void refreshNav() {
        boolean wide = nav.getOrientation() == LinearLayout.VERTICAL;
        for (int i = 0; i < nav.getChildCount(); i++) {
            Object tag = nav.getChildAt(i).getTag();
            if (tag instanceof String) {
                nav.removeViewAt(i);
                nav.addView(navItem((String) tag, wide), i);
            }
        }
    }

    private void showSection(String s, boolean animate) {
        content.removeAllViews();
        penArt = null; penLive = null;
        content.addView(hero());
        switch (s) {
            case "battery": battery(); break;
            case "pen": pen(); break;
            case "cover": cover(); break;
            case "mic": mic(); break;
            case "linux": linux(); break;
            case "system": system(); break;
            default: display(); break;
        }
        listenPen();
        contentScroll.scrollTo(0, 0);
        if (animate) u.stagger(content, 0, 55);
    }

    // ---------------------------------------------------------------- hero
    private View hero() {
        LinearLayout h = u.rowLayout();
        h.setPadding(u.dp(30), u.dp(26), u.dp(26), u.dp(26));
        h.setBackground(u.round(Ui.BLUE_C, 40));
        FrameLayout tablet = new FrameLayout(this);
        View screen = new View(this);
        android.graphics.drawable.GradientDrawable sg = u.round(Ui.BG, 16);
        sg.setStroke(u.dp(4), Ui.BLUE);
        screen.setBackground(sg);
        tablet.addView(screen, new FrameLayout.LayoutParams(u.dp(132), u.dp(88), Gravity.CENTER));
        Ui.ShapeView sh = new Ui.ShapeView(this, Ui.COOKIE, Ui.BLUE, 24);
        tablet.addView(sh, new FrameLayout.LayoutParams(u.dp(44), u.dp(44), Gravity.CENTER));
        h.addView(tablet, new LinearLayout.LayoutParams(u.dp(140), u.dp(96)));
        LinearLayout tx = u.column();
        tx.addView(u.text("Xiaomi Pad 5", 30, Ui.ON_BLUE_C, 620));
        tx.addView(u.text("Googlebook OS " + UpdateChecker.installedVersion(), 17, Ui.ON_BLUE_C, 430), u.top(4));
        LinearLayout.LayoutParams txp = new LinearLayout.LayoutParams(0, -2, 1);
        txp.leftMargin = u.dp(24);
        h.addView(tx, txp);
        int batt = getSystemService(BatteryManager.class).getIntProperty(BatteryManager.BATTERY_PROPERTY_CAPACITY);
        h.addView(stat(batt + "%", u.t("Battery", "Batteria")));
        String[] pen = sysprop("debug.gbos.pen").split(" ");
        if (pen.length >= 3 && !pen[2].equals("0")) {
            LinearLayout.LayoutParams sp = new LinearLayout.LayoutParams(-2, -2);
            sp.leftMargin = u.dp(10);
            h.addView(stat(pen[2] + "%", u.t("Pen", "Penna")), sp);
        }
        h.setLayoutParams(new LinearLayout.LayoutParams(-1, -2));
        return h;
    }

    private View stat(String value, String label) {
        LinearLayout s = u.column();
        s.setPadding(u.dp(18), u.dp(12), u.dp(22), u.dp(14));
        s.setBackground(u.round(Ui.BLUE_D, 24));
        s.setMinimumWidth(u.dp(104));
        s.addView(u.text(value, 26, Ui.ON_BLUE_C, 640));
        s.addView(u.text(label, 14, Ui.ON_BLUE_C, 450));
        return s;
    }

    private void heading(String title) {
        TextView t = u.text(title, 24, Ui.TEXT, 620);
        t.setPadding(u.dp(8), 0, 0, 0);
        content.addView(t, u.top(30));
    }

    private LinearLayout addGroup() {
        LinearLayout g = u.group();
        content.addView(g, u.top(14));
        return g;
    }

    // ---------------------------------------------------------------- display
    private void display() {
        heading(u.t("Display", "Schermo"));
        LinearLayout g = addGroup();
        LinearLayout size = u.column();
        size.setPadding(u.dp(28), u.dp(22), u.dp(28), u.dp(20));
        LinearLayout top = u.rowLayout();
        top.addView(u.text(u.t("Text and app size", "Dimensioni di testo e app"), 20, Ui.TEXT, 550),
                new LinearLayout.LayoutParams(0, -2, 1));
        TextView val = u.text("", 17, Ui.BLUE, 640);
        top.addView(val);
        size.addView(top);
        LinearLayout sl = u.rowLayout();
        sl.addView(u.text("A", 15, Ui.TEXT3, 500));
        Ui.XSlider slider = new Ui.XSlider(this, MIN_DPI, MAX_DPI, STEP, Math.max(MIN_DPI, Math.min(MAX_DPI, current)),
                (v, done) -> { chosen = v; val.setText(dpiLabel()); });
        LinearLayout.LayoutParams slp = new LinearLayout.LayoutParams(0, -2, 1);
        slp.leftMargin = u.dp(14); slp.rightMargin = u.dp(14);
        sl.addView(slider, slp);
        sl.addView(u.text("A", 26, Ui.TEXT3, 500));
        size.addView(sl, u.top(10));
        LinearLayout btns = u.rowLayout();
        btns.setGravity(Gravity.END | Gravity.CENTER_VERTICAL);
        btns.addView(u.button(u.t("Reset", "Ripristina"), Ui.TEXTB, 48, () -> {
            chosen = physical; slider.setValue(physical); val.setText(dpiLabel()); apply("reset");
        }));
        LinearLayout.LayoutParams ap = new LinearLayout.LayoutParams(-2, -2);
        ap.leftMargin = u.dp(8);
        btns.addView(u.button(u.t("Apply", "Applica"), Ui.FILLED, 48, () -> apply(String.valueOf(chosen))), ap);
        size.addView(btns, u.top(8));
        val.setText(dpiLabel());
        g.addView(size, new LinearLayout.LayoutParams(-1, -2));

        String rate = readOta("refresh", "120");
        LinearLayout seg = u.segmented(new String[] {"60 Hz", "120 Hz"}, rate.equals("60") ? 0 : 1, i -> {
            if (request("refresh", i == 0 ? "60" : "120")) showSection(section, false);
        });
        g.addView(u.row(u.t("Refresh rate", "Frequenza di aggiornamento"),
                u.t("120 Hz is smoother, 60 Hz saves battery.", "120 Hz è più fluido, 60 Hz consuma meno."), seg));
        u.regroup(g);
    }

    private String dpiLabel() {
        String tag = chosen == physical ? u.t(" · default", " · predefinita") : chosen == current ? u.t(" · current", " · attuale") : "";
        return chosen + " dpi" + tag;
    }

    // ---------------------------------------------------------------- battery
    private void battery() {
        heading(u.t("Power mode", "Modalità di consumo"));
        String cur = powerMode();
        String[][] modes = {
            {"performance", u.t("Performance", "Prestazioni"), u.t("Always at full speed. Best with the charger plugged in.",
                    "Sempre al massimo. Ideale con il caricatore collegato.")},
            {"normal", u.t("Balanced", "Bilanciata"), u.t("Fast when needed, light when idle. Recommended.",
                    "Veloce quando serve, leggera a riposo. Consigliata.")},
            {"saver", u.t("Battery saver", "Risparmio"), u.t("A calmer processor to last all day.",
                    "Processore più calmo per durare tutta la giornata.")}};
        float[][] shapes = {Ui.BURST, Ui.CLOVER, Ui.CIRCLE};
        int[] colors = {Ui.YELLOW, Ui.BLUE, Ui.GREEN};
        LinearLayout row = new LinearLayout(this);
        for (int i = 0; i < modes.length; i++) {
            String[] m = modes[i];
            boolean on = m[0].equals(cur);
            LinearLayout card = u.column();
            card.setPadding(u.dp(26), u.dp(26), u.dp(26), u.dp(26));
            card.setBackground(u.ripple(u.round(on ? Ui.BLUE_C : Ui.S1, on ? 48 : 28), 0x22A8C7FA));
            FrameLayout top = new FrameLayout(this);
            top.addView(new Ui.ShapeView(this, shapes[i], on ? Ui.BLUE : colors[i], on ? 20 : 6),
                    new FrameLayout.LayoutParams(u.dp(68), u.dp(68)));
            if (on) top.addView(u.badge(R.drawable.ic_x_check, Ui.ON_BLUE, Ui.BLUE, 40),
                    new FrameLayout.LayoutParams(u.dp(40), u.dp(40), Gravity.END | Gravity.TOP));
            card.addView(top, new LinearLayout.LayoutParams(-1, u.dp(72)));
            card.addView(u.text(m[1], 26, on ? Ui.ON_BLUE_C : Ui.TEXT, 620), u.top(34));
            card.addView(u.text(m[2], 16, on ? Ui.ON_BLUE_C : Ui.TEXT3, 430), u.top(6));
            card.setClickable(true);
            card.setOnClickListener(v -> { if (request("power_mode", m[0])) showSection(section, false); });
            LinearLayout.LayoutParams p = new LinearLayout.LayoutParams(0, -1, 1);
            if (i > 0) p.leftMargin = u.dp(14);
            row.addView(card, p);
        }
        content.addView(row, u.top(14));

        heading(u.t("Standby", "Standby"));
        LinearLayout g = addGroup();
        g.addView(u.switchRow(u.t("Light standby", "Standby leggero"),
                u.t("With the screen off the tablet rests without deep sleep, which could make it restart. Uses a little more battery.",
                        "A schermo spento il tablet riposa senza sospensione profonda, che poteva farlo riavviare. Consuma un po' di più."),
                !readOta("light_standby", "1").equals("0"), on -> request("light_standby", on ? "1" : "0")));
        u.regroup(g);
    }

    // ---------------------------------------------------------------- pen
    private String penButton = PenButtons.PRIMARY, penGesture = PenButtons.PRESS;

    private void pen() {
        // side by side when the window is wide enough, else the pen card on top
        int avail = getResources().getConfiguration().screenWidthDp - (nav.getOrientation() == LinearLayout.VERTICAL ? 290 : 0) - 70;
        boolean side = avail >= 1050;
        LinearLayout split = new LinearLayout(this);
        split.setOrientation(side ? LinearLayout.HORIZONTAL : LinearLayout.VERTICAL);
        LinearLayout left = side ? u.column() : u.rowLayout();
        left.setPadding(u.dp(26), u.dp(26), u.dp(26), u.dp(22));
        left.setBackground(u.round(Ui.S1, 40));
        LinearLayout texts = u.column();
        texts.addView(u.text(u.t("Pen buttons", "Pulsanti della penna"), 30, Ui.TEXT, 620));
        texts.addView(u.text(u.t("A shortcut for a press and one for a long press of each button.",
                "Una scorciatoia per la pressione e una per la pressione lunga di ogni pulsante."), 16, Ui.TEXT3, 430), u.top(6));
        LinearLayout buttons = u.segmented(new String[] {u.t("Lower", "Inferiore"), u.t("Upper", "Superiore")},
                penButton.equals(PenButtons.PRIMARY) ? 0 : 1, i -> {
                    penButton = i == 0 ? PenButtons.PRIMARY : PenButtons.SECONDARY; showSection(section, false);
                }, true);
        penArt = new PenArt(this);
        penArt.select(penButton);
        if (side) {
            left.addView(texts);
            left.addView(penArt, new LinearLayout.LayoutParams(-1, u.dp(330)));
            left.addView(buttons, u.top(8));
            split.addView(left, new LinearLayout.LayoutParams(u.dp(400), -2));
        } else {
            left.addView(penArt, new LinearLayout.LayoutParams(u.dp(200), u.dp(240)));
            texts.addView(buttons, u.top(22));
            LinearLayout.LayoutParams tp = new LinearLayout.LayoutParams(0, -2, 1);
            tp.leftMargin = u.dp(16);
            left.addView(texts, tp);
            split.addView(left, new LinearLayout.LayoutParams(-1, -2));
        }

        // right: gesture, actions, test area
        LinearLayout right = u.column();
        LinearLayout top = u.rowLayout();
        LinearLayout tabs = u.segmented(new String[] {u.t("Press", "Pressione"), u.t("Long press", "Pressione lunga")},
                penGesture.equals(PenButtons.PRESS) ? 0 : 1, i -> {
                    penGesture = i == 0 ? PenButtons.PRESS : PenButtons.HOLD; showSection(section, false);
                });
        top.addView(tabs);
        top.addView(new View(this), new LinearLayout.LayoutParams(0, 1, 1));
        top.addView(u.text(u.t("Shortcuts", "Scorciatoie"), 16, Ui.TEXT2, 500));
        LinearLayout.LayoutParams swp = new LinearLayout.LayoutParams(-2, -2);
        swp.leftMargin = u.dp(12);
        top.addView(u.xswitch(PenButtons.enabled(this), on -> {
            PenButtons.prefs(this).edit().putBoolean("enabled", on).apply(); return true;
        }), swp);
        right.addView(top);
        right.addView(u.text(buttonName(penButton) + " · " + gestureName(penGesture), 26, Ui.TEXT, 620), u.top(24));

        String chosenAction = PenButtons.action(this, penButton, penGesture);
        GridLayout grid = new GridLayout(this);
        grid.setColumnCount(3);
        int idx = 0;
        for (String a : PenButtons.ACTIONS) {
            boolean on = a.equals(chosenAction);
            int[] tone = actionTone(a);
            LinearLayout tile = u.column();
            tile.setPadding(u.dp(18), u.dp(18), u.dp(18), u.dp(16));
            tile.setBackground(u.ripple(u.round(on ? tone[1] : Ui.S1, on ? 40 : 24), 0x22FFFFFF));
            tile.addView(u.badge(actionIcon(a), tone[0], tone[1], 48), new LinearLayout.LayoutParams(u.dp(48), u.dp(48)));
            tile.addView(u.text(actionName(a), 18, on ? tone[0] : Ui.TEXT, 620), u.top(16));
            tile.addView(u.text(actionDesc(a), 14, on ? tone[0] : Ui.TEXT3, 430), u.top(2));
            tile.setClickable(true);
            tile.setOnClickListener(v -> { PenButtons.setAction(this, penButton, penGesture, a); showSection(section, false); });
            GridLayout.LayoutParams gp = new GridLayout.LayoutParams(GridLayout.spec(idx / 3), GridLayout.spec(idx % 3, 1f));
            gp.width = 0;
            gp.height = u.dp(164);
            gp.setMargins(idx % 3 == 0 ? 0 : u.dp(5), idx < 3 ? 0 : u.dp(5), idx % 3 == 2 ? 0 : u.dp(5), u.dp(5));
            grid.addView(tile, gp);
            idx++;
        }
        right.addView(grid, u.top(16));

        LinearLayout testArea = u.column();
        testArea.setGravity(Gravity.CENTER);
        testArea.setPadding(u.dp(20), u.dp(22), u.dp(20), u.dp(22));
        android.graphics.drawable.GradientDrawable dash = u.round(0x00000000, 28);
        dash.setStroke(u.dp(2), Ui.OUTLINE, u.dp(10), u.dp(8));
        testArea.setBackground(dash);
        penLive = u.text(u.t("Hold the pen here and press a button to try it", "Avvicina la penna qui e premi un pulsante per provarlo"),
                17, Ui.TEXT3, 480);
        penLive.setGravity(Gravity.CENTER);
        testArea.addView(penLive);
        right.addView(testArea, u.top(10));
        TextView note = u.text(u.t("“App default” leaves the button to the app (Page down / Page up, handy for slides). A "
                        + "button with a shortcut on one of its gestures is no longer passed to apps. The pen must be connected via Bluetooth.",
                "“Predefinita dell'app” lascia il pulsante all'app (Pagina giù / su, comodo per le slide). Un pulsante con una "
                        + "scorciatoia su uno dei due gesti non arriva più alle app. La penna deve essere collegata via Bluetooth."), 14, Ui.TEXT3, 420);
        right.addView(note, u.top(12));

        LinearLayout.LayoutParams rp = side ? new LinearLayout.LayoutParams(0, -2, 1) : new LinearLayout.LayoutParams(-1, -2);
        if (side) rp.leftMargin = u.dp(24); else rp.topMargin = u.dp(26);
        split.addView(right, rp);
        content.addView(split, u.top(22));
    }

    /** Pen drawing: a tilted pen with its two side buttons; the selected one is blue, a gesture makes it pulse. */
    private class PenArt extends View {
        private final Paint p = new Paint(Paint.ANTI_ALIAS_FLAG);
        private String sel = PenButtons.PRIMARY, flash;
        private float glow;

        PenArt(android.content.Context c) { super(c); }

        void select(String b) { sel = b; invalidate(); }

        void flash(String b) {
            flash = b;
            android.animation.ValueAnimator a = android.animation.ValueAnimator.ofFloat(1f, 0f);
            a.setDuration(900);
            a.addUpdateListener(x -> { glow = (float) x.getAnimatedValue(); invalidate(); });
            a.start();
        }

        @Override protected void onDraw(Canvas cv) {
            float d = getResources().getDisplayMetrics().density, cx = getWidth() / 2f, cy = getHeight() / 2f;
            cv.save();
            cv.rotate(-16, cx, cy);
            float w = 58 * d, len = 250 * d, top = cy - len / 2;
            p.setColor(Ui.TEXT);
            cv.drawRoundRect(new RectF(cx - w / 2, top, cx + w / 2, top + len), w / 2, w / 2, p);
            android.graphics.Path tip = new android.graphics.Path();
            tip.moveTo(cx - w / 2 + 4 * d, top + len - 20 * d);
            tip.lineTo(cx + w / 2 - 4 * d, top + len - 20 * d);
            tip.lineTo(cx, top + len + 34 * d);
            tip.close();
            cv.drawPath(tip, p);
            p.setColor(Ui.BLUE);
            cv.drawRoundRect(new RectF(cx - 16 * d, top + 22 * d, cx + 16 * d, top + 29 * d), 4 * d, 4 * d, p);
            // side buttons: upper = secondary, lower (nearer the tip) = primary
            drawButton(cv, cx + w / 2 - 6 * d, top + 120 * d, PenButtons.SECONDARY, d);
            drawButton(cv, cx + w / 2 - 6 * d, top + 170 * d, PenButtons.PRIMARY, d);
            cv.restore();
        }

        private void drawButton(Canvas cv, float x, float y, String b, float d) {
            boolean on = b.equals(sel);
            if (b.equals(flash) && glow > 0) {
                p.setColor(Ui.BLUE);
                p.setAlpha(Math.round(90 * glow));
                cv.drawRoundRect(new RectF(x - 10 * d, y - 12 * d, x + 24 * d, y + 50 * d), 18 * d, 18 * d, p);
                p.setAlpha(255);
            }
            p.setColor(on ? Ui.BLUE : 0xFF8E96A3);
            cv.drawRoundRect(new RectF(x, y, x + 14 * d, y + 38 * d), 7 * d, 7 * d, p);
        }
    }

    private String buttonName(String b) {
        return b.equals(PenButtons.PRIMARY) ? u.t("Lower button", "Pulsante inferiore") : u.t("Upper button", "Pulsante superiore");
    }

    private String gestureName(String g) {
        return g.equals(PenButtons.PRESS) ? u.t("press", "pressione") : u.t("long press", "pressione lunga");
    }

    private String actionName(String a) {
        switch (a) {
            case "magic": return u.t("Magic Pointer", "Cursore magico");
            case "circle": return u.t("Circle to Search", "Cerchia e cerca");
            case "gemini": return "Gemini";
            case "shot": return "Screenshot";
            case "note": return u.t("Quick note", "Nota rapida");
            case "back": return u.t("Back", "Indietro");
            case "default": return u.t("App default", "Predefinita dell'app");
            default: return u.t("Nothing", "Nessuna azione");
        }
    }

    private String actionDesc(String a) {
        switch (a) {
            case "magic": return u.t("Point to ask Gemini", "Punta per chiedere a Gemini");
            case "circle": return u.t("Search what you see", "Cerca quello che vedi");
            case "gemini": return u.t("Talk or type to Gemini", "Parla o scrivi a Gemini");
            case "shot": return u.t("Capture the screen", "Cattura lo schermo");
            case "note": return u.t("Open a new note", "Apri una nuova nota");
            case "back": return u.t("Go back one step", "Torna indietro di un passo");
            case "default": return u.t("Page down / up, e.g. for slides", "Pagina giù / su, es. per le slide");
            default: return u.t("The button does nothing", "Il pulsante non fa nulla");
        }
    }

    private int actionIcon(String a) {
        switch (a) {
            case "magic": return R.drawable.ic_x_magic;
            case "circle": return R.drawable.ic_x_search;
            case "gemini": return R.drawable.ic_x_sparkle_fill;
            case "shot": return R.drawable.ic_x_screenshot;
            case "note": return R.drawable.ic_x_note;
            case "back": return R.drawable.ic_x_back;
            case "default": return R.drawable.ic_x_rclick;
            default: return R.drawable.ic_x_none;
        }
    }

    /** {container, accent} */
    private int[] actionTone(String a) {
        switch (a) {
            case "magic": case "gemini": return new int[] {Ui.BLUE_C, Ui.BLUE};
            case "circle": return new int[] {Ui.GREEN_C, Ui.GREEN};
            case "shot": return new int[] {Ui.YELLOW_C, Ui.YELLOW};
            case "note": return new int[] {Ui.CORAL_C, Ui.CORAL};
            case "default": return new int[] {Ui.PURPLE_C, Ui.PURPLE};
            default: return new int[] {Ui.S3, Ui.TEXT2};
        }
    }

    // ---------------------------------------------------------------- cover and sensors
    private void cover() {
        heading(u.t("Cover and sensors", "Cover e sensori"));
        LinearLayout g = addGroup();
        g.addView(u.switchRow(u.t("Lock when the cover is closed", "Blocca quando chiudi la cover"),
                u.t("Closing the keyboard cover turns off the screen and locks the tablet. Opening it wakes it up.",
                        "Chiudere la cover con tastiera spegne lo schermo e blocca il tablet. Aprirla lo riattiva."),
                Settings.Global.getInt(getContentResolver(), "lid_behavior", 0) != 0, on -> {
                    try {
                        Settings.Global.putInt(getContentResolver(), "lid_behavior", on ? 1 : 0);
                        return request("lid", on ? "1" : "0");
                    } catch (SecurityException e) {
                        Toast.makeText(this, "Not allowed on this build", Toast.LENGTH_LONG).show();
                        return false;
                    }
                }));
        g.addView(u.switchRow(u.t("Auto-rotate screen", "Rotazione automatica"),
                u.t("Turns the screen when you rotate the tablet. Lying flat, it keeps the current orientation.",
                        "Gira lo schermo quando ruoti il tablet. Appoggiato sul tavolo mantiene l'orientamento attuale."),
                readOta("autorotate", "0").equals("1"), on -> request("autorotate", on ? "1" : "0")));
        g.addView(u.switchRow(u.t("Auto-brightness", "Luminosità automatica"),
                u.t("Adjusts the brightness to the light around you. The brightness bar still works until the light changes.",
                        "Regola la luminosità in base alla luce intorno a te. La barra funziona finché la luce non cambia."),
                readOta("autobrightness", "0").equals("1"), on -> request("autobrightness", on ? "1" : "0")));
        u.regroup(g);
    }

    // ---------------------------------------------------------------- microphone
    private void mic() {
        heading(u.t("Microphone", "Microfono"));
        LinearLayout card = u.column();
        card.setPadding(u.dp(28), u.dp(26), u.dp(28), u.dp(24));
        card.setBackground(u.round(Ui.S1, 32));
        LinearLayout top = u.rowLayout();
        Ui.ShapeView sh = new Ui.ShapeView(this, Ui.SOFT, Ui.S3, 0);
        top.addView(sh, new LinearLayout.LayoutParams(u.dp(64), u.dp(64)));
        LinearLayout tx = u.column();
        tx.addView(u.text(u.t("Check the microphones", "Controlla i microfoni"), 22, Ui.TEXT, 600));
        tx.addView(u.text(u.t("See whether the built-in microphones work in this startup.",
                "Verifica che i microfoni integrati funzionino in questo avvio."), 16, Ui.TEXT3, 430), u.top(4));
        LinearLayout.LayoutParams tp = new LinearLayout.LayoutParams(0, -2, 1);
        tp.leftMargin = u.dp(20);
        top.addView(tx, tp);
        card.addView(top);
        TextView status = u.text("", 18, Ui.TEXT, 520);
        status.setVisibility(View.GONE);
        card.addView(status, u.top(18));
        LinearLayout btns = u.rowLayout();
        btns.setGravity(Gravity.END | Gravity.CENTER_VERTICAL);
        Ui.Btn restart = u.button(u.t("Restart now", "Riavvia ora"), Ui.FILLED, 48, () -> {
            if (request("reboot_now", "1")) Toast.makeText(this, u.t("Restarting…", "Riavvio…"), Toast.LENGTH_SHORT).show();
        });
        restart.setVisibility(View.GONE);
        Ui.Btn check = u.button(u.t("Check", "Controlla"), Ui.TONAL, 48, null);
        check.setOnClickListener(v -> {
            String st = sysprop("debug.gbos.mic");
            status.setVisibility(View.VISIBLE);
            if (st.equals("ok")) {
                status.setText(u.t("The microphone is working.", "Il microfono funziona."));
                status.setTextColor(Ui.GREEN);
                sh.morphTo(Ui.COOKIE, Ui.GREEN);
                restart.setVisibility(View.GONE);
            } else if (st.equals("restart")) {
                status.setText(u.t("The microphone isn't available in this startup: the sound system was slow to start. "
                        + "Restart the tablet to turn it on.", "Il microfono non è disponibile in questo avvio: il sistema "
                        + "audio era lento a partire. Riavvia il tablet per accenderlo."));
                status.setTextColor(Ui.TEXT);
                sh.morphTo(Ui.BURST, Ui.YELLOW);
                restart.setVisibility(View.VISIBLE);
            } else {
                status.setText(u.t("The sound system is still starting. Try again in a minute.",
                        "Il sistema audio sta ancora partendo. Riprova tra un minuto."));
                status.setTextColor(Ui.TEXT2);
                sh.morphTo(Ui.CLOVER, Ui.BLUE);
                restart.setVisibility(View.GONE);
            }
            u.springIn(status, 0);
        });
        btns.addView(check);
        LinearLayout.LayoutParams rp = new LinearLayout.LayoutParams(-2, -2);
        rp.leftMargin = u.dp(8);
        btns.addView(restart, rp);
        card.addView(btns, u.top(18));
        content.addView(card, u.top(14));
    }

    // ---------------------------------------------------------------- Linux
    /** Ultime righe del registro di gbos-linux per l'utente (files/ota/linux_log), "" se non c'è. */
    private String linuxLog(int lines) {
        try {
            java.util.List<String> all = java.nio.file.Files.readAllLines(
                    new File(new File(getExternalFilesDir(null), "ota"), "linux_log").toPath());
            return String.join("\n", all.subList(Math.max(0, all.size() - lines), all.size()));
        } catch (Exception e) { return ""; }
    }

    /** Riquadro del registro: testo a spaziatura fissa su superficie scura, scorre in fondo. */
    private TextView logBox(LinearLayout card, String text) {
        TextView log = u.text(text, 13, Ui.TEXT2, 400);
        log.setTypeface(android.graphics.Typeface.MONOSPACE);
        log.setLineSpacing(0, 1.25f);
        log.setPadding(u.dp(16), u.dp(12), u.dp(16), u.dp(12));
        log.setBackground(u.round(Ui.BG, 18));
        card.addView(log, u.top(14));
        return log;
    }

    private boolean linuxArchive() {
        return new File(new File(getExternalFilesDir(null), "linux"), "debian.tar.gz").isFile();
    }

    private void linux() {
        heading("Linux");
        String ls = readOta("linux_status", "none");
        boolean running = ls.equals("running");
        boolean busy = ls.equals("installing") || ls.equals("removing");
        LinearLayout card = u.column();
        card.setPadding(u.dp(28), u.dp(26), u.dp(28), u.dp(24));
        card.setBackground(u.round(running ? Ui.GREEN_C : Ui.S1, 32));
        LinearLayout top = u.rowLayout();
        top.addView(u.badge(R.drawable.ic_x_linux, running ? Ui.GREEN : Ui.S3, running ? Ui.GREEN_C : Ui.TEXT2, 56),
                new LinearLayout.LayoutParams(u.dp(56), u.dp(56)));
        LinearLayout tx = u.column();
        tx.addView(u.text(u.t("Linux development environment", "Ambiente di sviluppo Linux"), 22,
                running ? Ui.ON_GREEN_C : Ui.TEXT, 600));
        String lsText = running ? u.t("Debian is running.", "Debian è in esecuzione.")
                : ls.equals("ready") ? u.t("Debian is installed. It starts when you open the Terminal or a Linux app.",
                        "Debian è installato. Parte quando apri il Terminale o un'app Linux.")
                : ls.equals("installing") ? u.t("Debian is being installed…", "Installazione di Debian in corso…")
                : ls.equals("removing") ? u.t("Linux is being removed…", "Rimozione di Linux in corso…")
                : ls.startsWith("error") ? u.t("Setting up Linux failed. Reinstall it, or open the Terminal to try again.",
                        "L'installazione di Linux non è riuscita. Reinstallalo, o apri il Terminale per riprovare.")
                : u.t("Debian Linux with a terminal, developer tools and Flathub apps, next to Android.",
                        "Debian Linux con terminale, strumenti di sviluppo e app di Flathub, accanto ad Android.");
        TextView lsv = u.text(lsText, 16, running ? Ui.ON_GREEN_C : Ui.TEXT3, 430);
        tx.addView(lsv, u.top(4));
        LinearLayout.LayoutParams tp = new LinearLayout.LayoutParams(0, -2, 1);
        tp.leftMargin = u.dp(20);
        top.addView(tx, tp);
        card.addView(top);

        if (busy) {
            // avanzamento dal vivo: fase · percentuale, barra, ultime righe del registro (ogni secondo)
            TextView phase = u.text("", 16, Ui.TEXT, 500);
            card.addView(phase, u.top(20));
            FrameLayout track = new FrameLayout(this);
            track.setBackground(u.round(Ui.S3, 6));
            View fill = new View(this);
            fill.setBackground(u.round(Ui.BLUE, 6));
            track.addView(fill, new FrameLayout.LayoutParams(0, -1));
            card.addView(track, new LinearLayout.LayoutParams(-1, u.dp(8)) {{ topMargin = u.dp(10); }});
            TextView log = logBox(card, linuxLog(12));
            Runnable tick = new Runnable() {
                @Override public void run() {
                    if (!section.equals("linux") || isFinishing()) return;
                    String st = readOta("linux_status", "none");
                    if (!st.equals("installing") && !st.equals("removing")) {
                        // reinstallazione senza archivio: tolto Linux, il Terminale lo riscarica e lo installa
                        if (st.equals("none") && getSharedPreferences("linux", MODE_PRIVATE).getBoolean("reinstall", false)) {
                            getSharedPreferences("linux", MODE_PRIVATE).edit().putBoolean("reinstall", false).apply();
                            startActivity(new Intent().setClassName(TabletSettingsActivity.this,
                                    "com.gbos.penstatus.LinuxActivity").putExtra("auto_setup", true));
                        }
                        showSection(section, false);
                        return;
                    }
                    Object[] p = LinuxProgress.read(TabletSettingsActivity.this);
                    int pct = (Integer) p[0];
                    boolean removing = st.equals("removing");
                    phase.setText(removing ? u.t("Removing Linux", "Rimozione di Linux")
                            : p[1] + (pct >= 0 ? " · " + pct + "%" : ""));
                    int w = track.getWidth();
                    FrameLayout.LayoutParams fp = (FrameLayout.LayoutParams) fill.getLayoutParams();
                    fp.width = removing ? w : (int) (w * Math.max(0, pct) / 100f);
                    fill.setLayoutParams(fp);
                    fill.setAlpha(removing ? 0.45f : 1f);
                    String l = linuxLog(12);
                    if (!l.contentEquals(log.getText())) log.setText(l);
                    h.postDelayed(this, 1000);
                }
            };
            h.post(tick);
            content.addView(card, u.top(14));
            return;
        }

        // conferme (una alla volta) per Rimuovi e Reinstalla
        TextView confirm = u.text("", 17, Ui.TEXT, 500);
        confirm.setVisibility(View.GONE);
        card.addView(confirm, u.top(16));
        // registro dell'ultima operazione (installazione, reinstallazione, rimozione), a richiesta
        String last = linuxLog(40);
        TextView log = null;
        if (!last.isEmpty()) {
            log = logBox(card, last);
            log.setVisibility(View.GONE);
        }
        final TextView logF = log;
        LinearLayout btns = u.rowLayout();
        btns.setGravity(Gravity.END | Gravity.CENTER_VERTICAL);
        Ui.Btn logBtn = u.button(u.t("Log", "Log"), Ui.TEXTB, 48, null);
        Ui.Btn remove = u.button(u.t("Remove", "Rimuovi"), Ui.TEXTB, 48, null);
        Ui.Btn reinstall = u.button(u.t("Reinstall", "Reinstalla"), Ui.TEXTB, 48, null);
        Ui.Btn stop = u.button(u.t("Stop", "Ferma"), Ui.TONAL, 48, null);
        Ui.Btn open = u.button(ls.equals("none") ? u.t("Set up", "Configura") : u.t("Open Terminal", "Apri il Terminale"),
                Ui.FILLED, 48, () -> startActivity(new Intent().setClassName(this, "com.gbos.penstatus.LinuxActivity")));
        logBtn.setOnClickListener(v -> {
            if (logF == null) return;
            boolean show = logF.getVisibility() == View.GONE;
            logF.setVisibility(show ? View.VISIBLE : View.GONE);
            if (show) u.springIn(logF, 0);
        });
        stop.setOnClickListener(v -> {
            if (request("linux_cmd", "stop")) { lsv.setText(u.t("Stopping Debian…", "Arresto di Debian…")); stop.setVisibility(View.GONE); }
        });
        final String[] pending = {""};
        remove.setOnClickListener(v -> {
            if (!pending[0].equals("remove")) {
                pending[0] = "remove";
                confirm.setText(u.t("Remove Linux and all the files in it? Your Download folder is not touched.",
                        "Rimuovere Linux e tutti i file al suo interno? La cartella Download non viene toccata."));
                confirm.setVisibility(View.VISIBLE);
                u.springIn(confirm, 0);
                remove.setText(u.t("Yes, remove", "Sì, rimuovi"));
                reinstall.setText(u.t("Reinstall", "Reinstalla"));
            } else if (remove.isEnabled() && request("linux_cmd", "remove")) {
                remove.setEnabled(false); reinstall.setEnabled(false);   // un solo tocco: niente richieste doppie
                getSharedPreferences("linux", MODE_PRIVATE).edit().putBoolean("reinstall", false).apply();
                h.postDelayed(() -> showSection(section, false), 1500);
                confirm.setVisibility(View.GONE);
                lsv.setText(u.t("Removing Linux…", "Rimozione di Linux…"));
            }
        });
        reinstall.setOnClickListener(v -> {
            if (!pending[0].equals("reinstall")) {
                pending[0] = "reinstall";
                confirm.setText(u.t("Reinstall Linux from scratch? Everything inside Linux is deleted (apps, settings, "
                                + "files in the Linux home) and a clean Debian is set up. Your Download folder is not touched.",
                        "Reinstallare Linux da capo? Tutto ciò che è in Linux viene cancellato (app, impostazioni, file "
                                + "nella home di Linux) e viene installato un Debian pulito. La cartella Download non viene toccata."));
                confirm.setVisibility(View.VISIBLE);
                u.springIn(confirm, 0);
                reinstall.setText(u.t("Yes, reinstall", "Sì, reinstalla"));
                remove.setText(u.t("Remove", "Rimuovi"));
            } else if (reinstall.isEnabled()) {
                reinstall.setEnabled(false); remove.setEnabled(false);   // un solo tocco: niente richieste doppie
                // con l'archivio già scaricato: rimozione + installazione in un passo (gbos-linux reinstall);
                // senza: rimozione, poi il Terminale lo riscarica (ripresa nel tick dello stato "removing")
                boolean ok = linuxArchive() ? request("linux_cmd", "reinstall") : request("linux_cmd", "remove");
                if (ok) {
                    getSharedPreferences("linux", MODE_PRIVATE).edit().putBoolean("reinstall", !linuxArchive()).apply();
                    confirm.setVisibility(View.GONE);
                    lsv.setText(u.t("Reinstalling Linux…", "Reinstallazione di Linux…"));
                    h.postDelayed(() -> showSection(section, false), 1500);
                }
            }
        });
        if (!running) stop.setVisibility(View.GONE);
        if (ls.equals("none")) { remove.setVisibility(View.GONE); reinstall.setVisibility(View.GONE); }
        if (logF == null) logBtn.setVisibility(View.GONE);
        btns.addView(logBtn);
        for (View b : new View[]{remove, reinstall, stop, open}) {
            LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(-2, -2);
            lp.leftMargin = u.dp(8);
            btns.addView(b, lp);
        }
        card.addView(btns, u.top(18));
        content.addView(card, u.top(14));
        if (running || ls.equals("ready")) storeRow();
    }

    private final android.os.Handler h = new android.os.Handler(android.os.Looper.getMainLooper());

    /** App store (GNOME Software with Flathub) after the setup: gbos-linux "store" (linux_cmd), state in linux_store_status. */
    private void storeRow() {
        boolean installed = storeInstalled();
        String st = readOta("linux_store_status", "");
        boolean busy = st.equals("installing") && !installed && systemHasStore();
        LinearLayout g = addGroup();
        View end;
        if (installed) end = u.chip(u.t("Installed", "Installato"), Ui.GREEN_C, Ui.ON_GREEN_C);
        else if (busy) {
            Ui.WavyRing r = new Ui.WavyRing(this, 4);
            r.setIndeterminate(true);
            r.setMinimumWidth(u.dp(48));
            r.setMinimumHeight(u.dp(48));
            end = r;
        } else if (!systemHasStore()) end = null;
        else end = u.button(u.t("Install", "Installa"), Ui.FILLED, 48, () -> {
            if (LinuxApps.installStore(this)) showSection(section, false);
        });
        String desc = installed ? u.t("GNOME Software with Flathub: find it in your app list as Software.",
                "GNOME Software con Flathub: lo trovi nell'elenco delle app come Software.")
                : busy ? u.t("Installing… it takes a few minutes. You can keep using the tablet.",
                        "Installazione in corso… ci vuole qualche minuto. Puoi continuare a usare il tablet.")
                : st.equals("error") ? u.t("The installation didn't work: check the internet connection and try again.",
                        "L'installazione non è riuscita: controlla la connessione e riprova.")
                : !systemHasStore() ? u.t("Needs a newer Googlebook OS: update from System update.",
                        "Richiede un Googlebook OS più recente: aggiorna da Aggiornamento di sistema.")
                : u.t("GNOME Software with Flathub, to find and install thousands of Linux apps.",
                        "GNOME Software con Flathub, per cercare e installare migliaia di app Linux.");
        g.addView(u.row(u.t("Linux app store", "App store Linux"), desc, end));
        u.regroup(g);
        if (busy) h.postDelayed(() -> { if (section.equals("linux") && !isFinishing()) showSection(section, false); }, 4000);
    }

    private boolean systemHasStore() { return LinuxApps.systemHasStore(this); }

    private boolean storeInstalled() { return LinuxApps.storeInstalled(this); }

    private void writeOta(String name, String value) {
        try {
            File d = new File(getExternalFilesDir(null), "ota");
            d.mkdirs();
            try (FileOutputStream o = new FileOutputStream(new File(d, name))) { o.write(value.getBytes("UTF-8")); }
        } catch (Exception ignored) { }
    }

    // ---------------------------------------------------------------- system
    static final String KSU_VERSION = "v3.4.2";
    static final String KSU_MANAGER = "https://github.com/KernelSU-Next/KernelSU-Next/releases/tag/" + KSU_VERSION;

    private void system() {
        heading(u.t("System", "Sistema"));
        LinearLayout g = addGroup();
        Ui.Btn upd = u.button(u.t("Open", "Apri"), Ui.TONAL, 48,
                () -> startActivity(new Intent(this, MainActivity.class)));
        g.addView(u.row(u.t("System update", "Aggiornamento di sistema"), "Googlebook OS " + UpdateChecker.installedVersion()
                + " · " + UpdateChecker.channelName(UpdateChecker.channel(this)), upd));
        String patch = sysprop("ro.build.version.security_patch");
        g.addView(u.row(u.t("Android security update", "Aggiornamento di sicurezza Android"), patch, null));
        g.addView(u.row(u.t("Device", "Dispositivo"), "Xiaomi Pad 5 (nabu) · Snapdragon 860", null));
        u.regroup(g);

        // optional root (KernelSU Next): gbos-ota writes the root image to the boot partition (root_cmd / root_status)
        String rs = readOta("root_status", "unavailable");
        if (rs.equals("unavailable")) return;
        heading("Root");
        LinearLayout r = addGroup();
        boolean want = rs.equals("on") || (rs.equals("reboot") && readOta("root_want", "").equals("on"));
        String sub = rs.equals("reboot") ? u.t("Restart the tablet to apply the change.", "Riavvia il tablet per applicare la modifica.")
                : rs.equals("error") ? u.t("The change could not be applied.", "Non è stato possibile applicare la modifica.")
                : u.t("KernelSU Next. Install the KernelSU Next Manager app below to manage root access. Some apps (banking, Google Wallet) may stop working.",
                      "KernelSU Next. Installa qui sotto l'app KernelSU Next Manager per gestire i permessi di root. Alcune app (banche, Google Wallet) potrebbero smettere di funzionare.");
        r.addView(u.switchRow(u.t("Root access", "Accesso root"), sub, want, on -> {
            request("root_want", on ? "on" : "off");
            boolean ok = request("root_cmd", on ? "on" : "off");
            if (ok) Toast.makeText(this, u.t("Restart the tablet to apply", "Riavvia il tablet per applicare"), Toast.LENGTH_LONG).show();
            return ok;
        }));
        // the manager must match the KernelSU Next version built into the root image (KSU_MANAGER below)
        Ui.Btn mg = u.button(u.t("Download", "Scarica"), Ui.TONAL, 48, () -> {
            try { startActivity(new Intent(Intent.ACTION_VIEW, android.net.Uri.parse(KSU_MANAGER))); } catch (Exception ignored) {}
        });
        r.addView(u.row("KernelSU Next Manager", u.t("Version " + KSU_VERSION + " (official, from GitHub)",
                "Versione " + KSU_VERSION + " (ufficiale, da GitHub)"), mg));
        if (rs.equals("reboot")) {
            Ui.Btn rb = u.button(u.t("Restart now", "Riavvia ora"), Ui.FILLED, 48, () -> request("reboot_now", "1"));
            r.addView(u.row(u.t("Restart required", "Riavvio necessario"), "", rb));
        }
        u.regroup(r);
    }

    // ---------------------------------------------------------------- names and icons
    private String sectionName(String s) {
        switch (s) {
            case "battery": return u.t("Battery", "Batteria");
            case "pen": return u.t("Pen", "Penna");
            case "cover": return u.t("Cover and sensors", "Cover e sensori");
            case "mic": return u.t("Microphone", "Microfono");
            case "linux": return "Linux";
            case "system": return u.t("System", "Sistema");
            default: return u.t("Display", "Schermo");
        }
    }

    private int sectionIcon(String s) {
        switch (s) {
            case "battery": return R.drawable.ic_x_battery;
            case "pen": return R.drawable.ic_x_pen;
            case "cover": return R.drawable.ic_x_cover;
            case "mic": return R.drawable.ic_x_mic;
            case "linux": return R.drawable.ic_x_linux;
            case "system": return R.drawable.ic_x_system;
            default: return R.drawable.ic_x_display;
        }
    }

    // ---------------------------------------------------------------- requests (gbos-ota)
    private static String sysprop(String name) {
        try {
            Process p = Runtime.getRuntime().exec(new String[] {"/system/bin/getprop", name});
            String v = new String(p.getInputStream().readAllBytes()).trim();
            p.waitFor();
            return v;
        } catch (Exception e) { return ""; }
    }

    private static int readPhysicalDensity(int fallback) {
        String v = sysprop("ro.sf.lcd_density");
        try { return v.isEmpty() ? fallback : Integer.parseInt(v); } catch (Exception e) { return fallback; }
    }

    /** Asks the vendor service (gbos-ota) to change the display density (value in dpi or "reset"). */
    private void apply(String value) {
        if (request("density", value)) Toast.makeText(this, u.t("Applying display size…", "Applico le dimensioni…"),
                Toast.LENGTH_SHORT).show();
    }

    private String readOta(String name, String def) {
        try {
            String v = new String(java.nio.file.Files.readAllBytes(
                    new File(new File(getExternalFilesDir(null), "ota"), name).toPath()), "UTF-8").trim();
            return v.isEmpty() ? def : v;
        } catch (Exception e) { return def; }
    }

    private String powerMode() {
        String v = readOta("power_mode", "normal");
        return v.equals("performance") || v.equals("saver") ? v : "normal";
    }

    /** Writes a request file for the vendor service gbos-ota in files/ota (written atomically). */
    private boolean request(String name, String value) {
        try {
            File dir = new File(getExternalFilesDir(null), "ota");
            dir.mkdirs();
            File tmp = new File(dir, name + ".tmp");
            try (FileOutputStream o = new FileOutputStream(tmp)) { o.write(value.getBytes("UTF-8")); }
            return tmp.renameTo(new File(dir, name));
        } catch (Exception e) {
            Toast.makeText(this, "Could not apply: " + e.getMessage(), Toast.LENGTH_LONG).show();
            return false;
        }
    }
}
