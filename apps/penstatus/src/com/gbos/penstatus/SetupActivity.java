package com.gbos.penstatus;

import android.accounts.AccountManager;
import android.animation.ObjectAnimator;
import android.app.Activity;
import android.app.KeyguardManager;
import android.app.admin.DevicePolicyManager;
import android.content.ComponentName;
import android.content.Intent;
import android.content.SharedPreferences;
import android.content.pm.PackageManager;
import android.content.res.ColorStateList;
import android.content.res.Configuration;
import android.graphics.Color;
import android.graphics.Typeface;
import android.graphics.drawable.ColorDrawable;
import android.graphics.drawable.GradientDrawable;
import android.graphics.drawable.RippleDrawable;
import android.net.ConnectivityManager;
import android.net.Network;
import android.net.NetworkCapabilities;
import android.os.Bundle;
import android.os.Handler;
import android.os.LocaleList;
import android.os.Looper;
import android.provider.Settings;
import android.util.TypedValue;
import android.view.Gravity;
import android.view.View;
import android.view.ViewGroup;
import android.view.WindowInsets;
import android.view.WindowInsetsController;
import android.view.animation.PathInterpolator;
import android.widget.FrameLayout;
import android.widget.ImageView;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.Switch;
import android.widget.TextView;

import java.io.File;
import java.io.FileOutputStream;
import java.util.Locale;

/**
 * Googlebook OS setup for the Xiaomi Pad 5, in place of Google's setup wizard (HOME + SETUP_WIZARD, priority above
 * Google's 5). Language, Wi-Fi, Google Account, screen lock, display, battery and sensors, Linux, updates. At the end
 * the device is marked as set up (device_provisioned, user_setup_complete) and this activity disables itself.
 *
 * Test without touching the provisioning state:
 *   adb shell am start -n com.gbos.devicehelper/com.gbos.penstatus.SetupActivity --ez test true
 */
public class SetupActivity extends Activity {
    private static final int BG = 0xFF1B1B1F, CARD = 0xFF26272B, CARD_SEL = 0xFF2E3A52, TEXT = 0xFFE3E3E3,
            TEXT2 = 0xFFC4C7C5, ACCENT = 0xFFA8C7FA, ON_ACCENT = 0xFF062E6F, TRACK = 0xFF3C4043, OUTLINE = 0xFF8E918F;
    private static final int REQ_WIFI = 1, REQ_ACCOUNT = 2, REQ_LOCK = 3;
    private static final String[] HELLO = {"Welcome", "Benvenuto", "Bienvenido", "Bienvenue", "Willkommen",
            "Bem-vindo", "欢迎", "ようこそ", "환영합니다", "Добро пожаловать", "Witamy", "Welkom", "Hoş geldiniz"};
    /** Languages with a translated setup: tag, name in that language. */
    private static final String[][] LANGS = {{"en-US", "English"}, {"it-IT", "Italiano"}, {"es-ES", "Español"},
            {"fr-FR", "Français"}, {"de-DE", "Deutsch"}, {"pt-BR", "Português"}};
    /** Pages: 0 welcome, 1 Wi-Fi, 2 account, 3 lock, 4 display, 5 power, 6 Linux, 7 updates, 8 done, 9 welcome back. */
    private static final int[] SETUP_FLOW = {0, 1, 2, 3, 4, 5, 6, 7, 8};
    private static final int[] UPDATE_FLOW = {9, 8}, UPDATE_REVIEW_FLOW = {9, 4, 5, 6, 7, 8};
    private int[] flow = SETUP_FLOW;
    private boolean update;
    private String fromVersion = "";

    private final Handler h = new Handler(Looper.getMainLooper());
    private int step;
    private boolean test, accountAdded;
    private TextView hello;
    private int helloIdx;
    private SharedPreferences prefs;

    @Override
    protected void onCreate(Bundle b) {
        super.onCreate(b);
        test = getIntent().getBooleanExtra("test", false)
                || getComponentName().getClassName().endsWith(".SetupPreview");
        update = getComponentName().getClassName().endsWith(".WelcomeBack");   // after a system update
        if (update) {
            flow = UPDATE_FLOW;
            fromVersion = getIntent().getStringExtra("from") == null ? "" : getIntent().getStringExtra("from");
        }
        if (!test && !update && isProvisioned(this)) {   // already set up (or updated from an older version): out of the way
            disableSelf(this);
            startActivity(new Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_HOME)
                    .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK));
            finish();
            return;
        }
        prefs = getSharedPreferences("setup", MODE_PRIVATE);
        if (!update) landscape();   // also in the setup preview, to try it
        if (b != null) {
            step = b.getInt("step");
            accountAdded = b.getBoolean("account");
            if (b.getBoolean("review")) flow = UPDATE_REVIEW_FLOW;
        }
        Ui.window(this);
        build();
    }

    @Override protected void onSaveInstanceState(Bundle b) {
        super.onSaveInstanceState(b);
        b.putInt("step", step);
        b.putBoolean("review", flow == UPDATE_REVIEW_FLOW);
        b.putBoolean("account", accountAdded);
    }

    @Override public void onConfigurationChanged(Configuration c) {   // language or display size changed
        super.onConfigurationChanged(c);
        build();
    }

    @Override protected void onResume() {
        super.onResume();
        int id = flow[step];
        if (id == 1 || id == 2 || id == 3) showStep(step, 0);   // Wi-Fi, account, lock: refresh the status
    }

    @Override protected void onDestroy() { super.onDestroy(); h.removeCallbacksAndMessages(null); }

    @Override public void onBackPressed() { if (step > 0) go(step - 1); }

    @Override protected void onActivityResult(int req, int res, Intent data) {
        if (req == REQ_ACCOUNT && res == RESULT_OK) accountAdded = true;
        showStep(step, 0);
    }

    // ---------------------------------------------------------------- frame
    // Welcome (0), done (8) and welcome back (9) are full pages; the other steps have the list of steps on the left,
    // a progress bar, the page and the buttons.
    private Ui u;

    private void build() {
        h.removeCallbacksAndMessages(null);
        u = new Ui(this);
        showStep(step, 0);
    }

    private void go(int s) {
        if (s < 0 || s >= flow.length) return;
        int dir = s > step ? 1 : -1;
        step = s;
        showStep(s, dir);
    }

    private void next() {
        if (step == flow.length - 1 || (flow == UPDATE_FLOW && step == 0)) { finishSetup(); return; }
        go(step + 1);
    }

    private void showStep(int s, int dir) {
        h.removeCallbacksAndMessages(null);
        int id = flow[s];
        View v = id == 0 || id == 8 || id == 9 ? page(id) : stepFrame(s, id);
        setContentView(v);
        if (dir != 0) {
            v.setAlpha(0f);
            v.setTranslationX(u.dp(56) * dir);
            v.animate().alpha(1f).translationX(0).setDuration(520).setInterpolator(Ui.EMPHASIZED).start();
        }
    }

    private static int titleRes(int id) {
        switch (id) {
            case 1: return R.string.wifi_title;
            case 2: return R.string.account_title;
            case 3: return R.string.lock_title;
            case 4: return R.string.display_title;
            case 5: return R.string.power_title;
            case 6: return R.string.linux_title;
            case 7: return R.string.updates_title;
            default: return R.string.done_title;
        }
    }

    private View stepFrame(int s, int id) {
        LinearLayout root = new LinearLayout(this);
        root.setBackgroundColor(Ui.BG);
        boolean wide = getResources().getConfiguration().screenWidthDp >= 900;
        // steps of this flow (welcome pages excluded)
        int first = flow[0] == 0 || flow[0] == 9 ? 1 : 0, total = flow.length - first, cur = s - first + 1;
        if (wide) {
            LinearLayout rail = u.column();
            rail.setPadding(u.dp(40), u.dp(52), u.dp(16), u.dp(32));
            rail.addView(u.label(u.t("Setup · " + cur + " of " + total, "Configurazione · " + cur + " di " + total)));
            for (int i = first; i < flow.length; i++) {
                boolean done = i < s, on = i == s;
                LinearLayout r = u.rowLayout();
                r.setPadding(u.dp(14), 0, u.dp(14), 0);
                TextView dot = u.text(done ? "\u2713" : String.valueOf(i - first + 1), 14, done ? Ui.GREEN_C : on ? Ui.ON_BLUE : Ui.TEXT3, 700);
                dot.setGravity(Gravity.CENTER);
                dot.setBackground(u.round(done ? Ui.GREEN : on ? Ui.BLUE : Ui.S3, 100));
                r.addView(dot, new LinearLayout.LayoutParams(u.dp(30), u.dp(30)));
                TextView t = u.text(getString(titleRes(flow[i])), 17, on ? Ui.ON_BLUE_C : done ? Ui.TEXT2 : Ui.TEXT3, on ? 640 : 460);
                t.setSingleLine(true);
                t.setEllipsize(android.text.TextUtils.TruncateAt.END);
                LinearLayout.LayoutParams tp = new LinearLayout.LayoutParams(0, -2, 1);
                tp.leftMargin = u.dp(14);
                r.addView(t, tp);
                if (on) r.setBackground(u.round(Ui.BLUE_C, 26));
                LinearLayout.LayoutParams rp = new LinearLayout.LayoutParams(-1, u.dp(52));
                rp.topMargin = i == first ? u.dp(18) : u.dp(4);
                rail.addView(r, rp);
            }
            root.addView(u.scroll(rail), new LinearLayout.LayoutParams(u.dp(320), -1));
        }
        LinearLayout right = u.column();
        right.setPadding(u.dp(wide ? 32 : 40), u.dp(52), u.dp(56), u.dp(36));
        FrameLayout bar = new FrameLayout(this);
        bar.setBackground(u.round(Ui.S3, 3));
        View fill = new View(this);
        fill.setBackground(u.round(Ui.BLUE, 3));
        bar.addView(fill, new FrameLayout.LayoutParams(0, -1));
        bar.post(() -> {
            FrameLayout.LayoutParams fp = (FrameLayout.LayoutParams) fill.getLayoutParams();
            fp.width = Math.round(bar.getWidth() * cur / (float) total);
            fill.setLayoutParams(fp);
        });
        right.addView(bar, new LinearLayout.LayoutParams(-1, u.dp(6)));
        View page = page(id);
        ScrollView sv = u.scroll(page);
        LinearLayout.LayoutParams svp = new LinearLayout.LayoutParams(-1, 0, 1);
        svp.topMargin = u.dp(40);
        right.addView(sv, svp);
        LinearLayout btns = u.rowLayout();
        if (s > 0) btns.addView(u.button(getString(R.string.setup_back), Ui.TONAL, () -> go(step - 1)));
        btns.addView(new View(this), new LinearLayout.LayoutParams(0, 1, 1));
        if (id >= 1 && id <= 3 && !stepDone(id)) btns.addView(u.button(getString(R.string.setup_skip), Ui.TEXTB, () -> go(step + 1)));
        LinearLayout.LayoutParams np = new LinearLayout.LayoutParams(-2, -2);
        np.leftMargin = u.dp(12);
        btns.addView(u.button(s == flow.length - 1 ? getString(R.string.setup_finish) : getString(R.string.setup_next),
                Ui.FILLED, this::next), np);
        right.addView(btns, u.top(20));
        root.addView(right, new LinearLayout.LayoutParams(0, -1, 1));
        u.stagger((ViewGroup) page, 120, 60);
        return root;
    }

    private boolean stepDone(int s) {
        if (s == 1) return online();
        if (s == 2) return accountAdded || hasGoogleAccount();
        if (s == 3) return getSystemService(KeyguardManager.class).isDeviceSecure();
        return false;
    }

    private View page(int s) {
        switch (s) {
            case 0: return welcome();
            case 1: return wifi();
            case 2: return account();
            case 3: return lock();
            case 4: return display();
            case 5: return power();
            case 6: return linux();
            case 7: return updates();
            case 9: return welcomeBack();
            default: return done();
        }
    }

    // ---------------------------------------------------------------- pages
    private View welcome() {
        FrameLayout root = new FrameLayout(this);
        root.setBackgroundColor(Ui.BG);
        boolean wide = getResources().getConfiguration().screenWidthDp >= 900;
        if (wide) {   // composition of turning shapes on the right
            FrameLayout art = new FrameLayout(this);
            art.addView(new Ui.ShapeView(this, Ui.COOKIE, Ui.BLUE, 10), shapeLp(420, 150, 40));
            art.addView(new Ui.ShapeView(this, Ui.CLOVER, Ui.GREEN, -7), shapeLp(300, 20, 330));
            art.addView(new Ui.ShapeView(this, Ui.BURST, Ui.YELLOW, 12), shapeLp(210, 400, 420));
            View pill = new View(this);
            pill.setBackground(u.round(Ui.CORAL, 60));
            art.addView(pill, shapeLpRect(120, 220, 60, 70));
            View dot = new View(this);
            dot.setBackground(u.round(Ui.PURPLE, 32));
            art.addView(dot, shapeLpRect(64, 64, 520, 300));
            pill.animate().translationY(-u.dp(14)).rotation(8).setDuration(3500).withEndAction(new Runnable() {
                boolean up = true;
                @Override public void run() {
                    up = !up;
                    pill.animate().translationY(up ? -u.dp(14) : 0).rotation(up ? 8 : 0).setDuration(3500).withEndAction(this).start();
                }
            }).start();
            FrameLayout.LayoutParams ap = new FrameLayout.LayoutParams(u.dp(640), u.dp(720), Gravity.END | Gravity.CENTER_VERTICAL);
            ap.rightMargin = -u.dp(40);
            root.addView(art, ap);
        }
        LinearLayout col = u.column();
        col.setPadding(u.dp(88), u.dp(64), u.dp(40), u.dp(48));
        LinearLayout brand = u.rowLayout();
        brand.addView(u.badge(R.drawable.ic_tablet, Ui.BLUE, Ui.ON_BLUE, 40), new LinearLayout.LayoutParams(u.dp(40), u.dp(40)));
        TextView bt = u.text("Googlebook OS · Xiaomi Pad 5", 18, Ui.TEXT2, 520);
        LinearLayout.LayoutParams btp = new LinearLayout.LayoutParams(-2, -2);
        btp.leftMargin = u.dp(12);
        brand.addView(bt, btp);
        col.addView(brand);
        col.addView(new View(this), new LinearLayout.LayoutParams(1, 0, 1));
        hello = u.text(HELLO[helloIdx], 112, Ui.TEXT, 620);
        hello.setSingleLine(true);
        col.addView(hello, new LinearLayout.LayoutParams(-1, -2));
        TextView sub = u.text(getString(R.string.welcome_sub), 24, Ui.TEXT2, 430);
        col.addView(sub, u.top(18));
        col.addView(u.label(getString(R.string.welcome_language)), u.top(40));
        String cur = getResources().getConfiguration().getLocales().get(0).getLanguage();
        LinearLayout langs = u.rowLayout();
        for (String[] l : LANGS) {
            boolean sel = Locale.forLanguageTag(l[0]).getLanguage().equals(cur);
            TextView c = u.text((sel ? "\u2713  " : "") + l[1], 16, sel ? Ui.ON_BLUE : Ui.TEXT2, sel ? 650 : 500);
            c.setGravity(Gravity.CENTER);
            c.setPadding(u.dp(18), 0, u.dp(18), 0);
            c.setBackground(u.ripple(u.round(sel ? Ui.BLUE : Ui.S2, 100), 0x22A8C7FA));
            c.setOnClickListener(v -> setLanguage(l[0]));
            LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(-2, u.dp(44));
            lp.rightMargin = u.dp(8);
            langs.addView(c, lp);
        }
        android.widget.HorizontalScrollView hs = new android.widget.HorizontalScrollView(this);
        hs.setHorizontalScrollBarEnabled(false);
        hs.addView(langs);
        col.addView(hs, u.top(12));
        LinearLayout cta = u.rowLayout();
        Ui.Btn start = u.button(getString(R.string.setup_start) + "   \u2192", Ui.FILLED, 64, this::next);
        cta.addView(start);
        Ui.Btn more = u.button(getString(R.string.welcome_more_languages), Ui.TEXTB, 64,
                () -> start(new Intent(Settings.ACTION_LOCALE_SETTINGS), 0));
        LinearLayout.LayoutParams mp = new LinearLayout.LayoutParams(-2, -2);
        mp.leftMargin = u.dp(12);
        cta.addView(more, mp);
        col.addView(cta, u.top(36));
        col.addView(new View(this), new LinearLayout.LayoutParams(1, 0, 1));
        root.addView(col, new FrameLayout.LayoutParams(wide ? u.dp(760) : -1, -1));
        u.stagger(col, 100, 70);
        h.postDelayed(cycle, 2200);
        return root;
    }

    private FrameLayout.LayoutParams shapeLp(int size, int x, int y) { return shapeLpRect(size, size, x, y); }

    private FrameLayout.LayoutParams shapeLpRect(int w, int hh, int x, int y) {
        FrameLayout.LayoutParams p = new FrameLayout.LayoutParams(u.dp(w), u.dp(hh));
        p.leftMargin = u.dp(x); p.topMargin = u.dp(y);
        return p;
    }

    private final Runnable cycle = new Runnable() {
        @Override public void run() {
            if ((flow[step] != 0 && flow[step] != 9) || hello == null) return;
            ObjectAnimator out = ObjectAnimator.ofFloat(hello, View.ALPHA, 1f, 0f).setDuration(350);
            out.addListener(new android.animation.AnimatorListenerAdapter() {
                @Override public void onAnimationEnd(android.animation.Animator a) {
                    helloIdx = (helloIdx + 1) % HELLO.length;
                    hello.setText(HELLO[helloIdx]);
                    ObjectAnimator.ofFloat(hello, View.ALPHA, 0f, 1f).setDuration(350).start();
                }
            });
            out.start();
            h.postDelayed(this, 2000);
        }
    };

    private View wifi() {
        LinearLayout col = header(R.string.wifi_title, R.string.wifi_desc);
        boolean on = online();
        col.addView(status(on ? R.drawable.ic_check : R.drawable.ic_info,
                getString(on ? R.string.wifi_connected : R.string.wifi_not_connected), on), margins(dp(28)));
        col.addView(wrapButton(button(getString(R.string.wifi_choose), !on,
                v -> start(new Intent(Settings.Panel.ACTION_WIFI), REQ_WIFI))), margins(dp(20)));
        if (!on) {   // the panel tells us nothing when it closes: check again every 2 s while on this page
            h.postDelayed(new Runnable() {
                @Override public void run() {
                    if (flow[step] != 1) return;
                    if (online()) showStep(step, 0); else h.postDelayed(this, 2000);
                }
            }, 2000);
        }
        return col;
    }

    private View account() {
        LinearLayout col = header(R.string.account_title, R.string.account_desc);
        boolean done = accountAdded || hasGoogleAccount();
        if (done) {
            col.addView(status(R.drawable.ic_check, getString(R.string.account_done), true), margins(dp(28)));
        } else if (!online()) {
            col.addView(status(R.drawable.ic_info, getString(R.string.account_needs_internet), false), margins(dp(28)));
        } else {
            col.addView(wrapButton(button(getString(R.string.account_signin), true, v -> {
                Intent i = new Intent(Settings.ACTION_ADD_ACCOUNT);
                i.putExtra(Settings.EXTRA_ACCOUNT_TYPES, new String[] {"com.google"});
                start(i, REQ_ACCOUNT);
            })), margins(dp(28)));
        }
        return col;
    }

    private View lock() {
        LinearLayout col = header(R.string.lock_title, R.string.lock_desc);
        if (getSystemService(KeyguardManager.class).isDeviceSecure()) {
            col.addView(status(R.drawable.ic_check, getString(R.string.lock_done), true), margins(dp(28)));
        } else {
            col.addView(wrapButton(button(getString(R.string.lock_set), true,
                    v -> start(new Intent(DevicePolicyManager.ACTION_SET_NEW_PASSWORD), REQ_LOCK))), margins(dp(28)));
        }
        return col;
    }

    private View display() {
        LinearLayout col = header(R.string.display_title, R.string.display_desc);
        col.addView(sectionTitle(R.string.display_size), margins(dp(28)));
        int cur = getResources().getDisplayMetrics().densityDpi;
        int[] dpis = {220, 250, 280};
        int[] names = {R.string.display_more, R.string.display_default, R.string.display_larger};
        LinearLayout row = new LinearLayout(this);
        for (int i = 0; i < dpis.length; i++) {
            final int d = dpis[i];
            boolean sel = Math.abs(cur - d) <= 5;
            LinearLayout card = optionCard(sel, v -> { if (request("density", String.valueOf(d))) { /* rebuilt on change */ } });
            card.setGravity(Gravity.CENTER_HORIZONTAL);
            TextView aa = text("Aa", 18 + i * 6, sel ? ACCENT : TEXT, "google-sans", Typeface.NORMAL);
            card.addView(aa);
            card.addView(text(getString(names[i]), 14, TEXT2, "google-sans-text", Typeface.NORMAL), wrapMargins(dp(6)));
            LinearLayout.LayoutParams p = new LinearLayout.LayoutParams(0, -2, 1);
            p.rightMargin = dp(12);
            row.addView(card, p);
        }
        col.addView(row, margins(dp(12)));

        col.addView(sectionTitle(R.string.refresh_title), margins(dp(28)));
        String rate = readOta("refresh", "120");
        LinearLayout rr = new LinearLayout(this);
        String[] rates = {"120", "60"};
        int[] rnames = {R.string.refresh_120, R.string.refresh_60};
        for (int i = 0; i < 2; i++) {
            final String r = rates[i];
            TextView chip = chip(getString(rnames[i]), rate.equals(r), v -> { request("refresh", r); showStep(step, 0); });
            LinearLayout.LayoutParams p = new LinearLayout.LayoutParams(0, dp(48), 1);
            p.rightMargin = dp(12);
            rr.addView(chip, p);
        }
        col.addView(rr, margins(dp(12)));
        return col;
    }

    private View power() {
        LinearLayout col = header(R.string.power_title, R.string.power_desc);
        String mode = readOta("power_mode", "normal");
        String[] modes = {"performance", "normal", "saver"};
        int[][] t = {{R.string.power_performance, R.string.power_performance_desc},
                {R.string.power_balanced, R.string.power_balanced_desc}, {R.string.power_saver, R.string.power_saver_desc}};
        LinearLayout row = new LinearLayout(this);
        for (int i = 0; i < 3; i++) {
            final String m = modes[i];
            boolean sel = mode.equals(m);
            LinearLayout card = optionCard(sel, v -> { request("power_mode", m); showStep(step, 0); });
            card.addView(text(getString(t[i][0]), 17, sel ? ACCENT : TEXT, "google-sans", Typeface.NORMAL));
            card.addView(text(getString(t[i][1]), 13, TEXT2, "google-sans-text", Typeface.NORMAL), margins(dp(6)));
            LinearLayout.LayoutParams p = new LinearLayout.LayoutParams(0, -1, 1);
            p.rightMargin = dp(12);
            row.addView(card, p);
        }
        col.addView(row, margins(dp(24)));
        col.addView(switchRow(R.string.sensor_rotate, R.string.sensor_rotate_desc, readOta("autorotate", "0").equals("1"),
                on -> request("autorotate", on ? "1" : "0")), margins(dp(20)));
        col.addView(switchRow(R.string.sensor_brightness, R.string.sensor_brightness_desc,
                readOta("autobrightness", "0").equals("1"), on -> request("autobrightness", on ? "1" : "0")), margins(dp(8)));
        col.addView(switchRow(R.string.sensor_cover, R.string.sensor_cover_desc,
                Settings.Global.getInt(getContentResolver(), "lid_behavior", 0) != 0, on -> {
                    try { Settings.Global.putInt(getContentResolver(), "lid_behavior", on ? 1 : 0); } catch (SecurityException ignored) { }
                    return request("lid", on ? "1" : "0");
                }), margins(dp(8)));
        return col;
    }

    private View linux() {
        LinearLayout col = header(R.string.linux_title, R.string.linux_desc);
        linuxChoices(col);
        col.addView(text(getString(R.string.linux_later), 14, TEXT2, "google-sans-text", Typeface.NORMAL), margins(dp(16)));
        return col;
    }

    /** "Set up Linux" + "App store" (GNOME Software, installato con Linux): pagina Linux del setup e Bentornato. */
    private void linuxChoices(LinearLayout col) {
        LinearLayout store = switchRow(R.string.linux_store, R.string.linux_store_desc, prefs.getBoolean("linux_store", true),
                on -> { prefs.edit().putBoolean("linux_store", on).apply(); return true; });
        store.setAlpha(prefs.getBoolean("linux", false) ? 1f : 0.4f);
        store.setEnabled(prefs.getBoolean("linux", false));
        col.addView(switchRow(R.string.linux_install, R.string.linux_install_desc, prefs.getBoolean("linux", false), on -> {
            prefs.edit().putBoolean("linux", on).apply();
            store.animate().alpha(on ? 1f : 0.4f).setDuration(150).start();
            store.setEnabled(on);
            return true;
        }), margins(dp(28)));
        col.addView(store, margins(dp(8)));
    }

    private View updates() {
        LinearLayout col = header(R.string.updates_title, R.string.updates_desc);
        col.addView(switchRow(R.string.updates_auto, R.string.updates_auto_desc,
                getSharedPreferences("updates", MODE_PRIVATE).getBoolean("auto", true), on -> {
                    getSharedPreferences("updates", MODE_PRIVATE).edit().putBoolean("auto", on).apply();
                    return true;
                }), margins(dp(28)));
        LinearLayout card = cardView();
        card.addView(text(getString(R.string.updates_privacy), 15, TEXT2, "google-sans-text", Typeface.NORMAL));
        col.addView(card, margins(dp(20)));
        col.addView(text(getString(R.string.updates_version, UpdateChecker.installedVersion()), 13, TEXT2,
                "google-sans-text", Typeface.NORMAL), margins(dp(16)));
        return col;
    }

    private static final String[] HELLO_BACK = {"Welcome back", "Bentornato", "Bienvenido de nuevo",
            "Bon retour", "Willkommen zurück", "Bem-vindo de volta", "おかえりなさい", "다시 오신 것을 환영합니다",
            "С возвращением", "Witaj ponownie", "Welkom terug", "Tekrar hoş geldiniz"};

    private View welcomeBack() {
        LinearLayout page = u.column();
        page.setPadding(u.dp(64), u.dp(52), u.dp(64), u.dp(44));
        String version = UpdateChecker.installedVersion();
        boolean wide = getResources().getConfiguration().screenWidthDp >= 900;
        // top: greeting, version and buttons | trailer
        LinearLayout top = new LinearLayout(this);
        top.setOrientation(wide ? LinearLayout.HORIZONTAL : LinearLayout.VERTICAL);
        LinearLayout left = u.column();
        hello = u.text(getString(R.string.wb_title), 30, Ui.TEXT2, 500);
        hello.setSingleLine(true);
        left.addView(hello);
        TextView ver = u.text(version, 120, Ui.BLUE, 700);
        ver.setSingleLine(true);
        left.addView(ver, u.top(2));
        left.addView(u.text(getString(R.string.wb_sub, version), 19, Ui.TEXT2, 430), u.top(8));
        LinearLayout btns = u.rowLayout();
        btns.addView(u.button(getString(R.string.setup_continue), Ui.FILLED, this::next));
        if (flow == UPDATE_FLOW) {
            LinearLayout.LayoutParams rp = new LinearLayout.LayoutParams(-2, -2);
            rp.leftMargin = u.dp(12);
            btns.addView(u.button(getString(R.string.wb_review), Ui.OUTLINED, () -> { flow = UPDATE_REVIEW_FLOW; go(1); }), rp);
        }
        left.addView(btns, u.top(30));
        top.addView(left, wide ? new LinearLayout.LayoutParams(0, -2, 1) : new LinearLayout.LayoutParams(-1, -2));
        Trailer tr = new Trailer(this, u, 36);
        LinearLayout.LayoutParams tp = wide ? new LinearLayout.LayoutParams(u.dp(560), u.dp(350))
                : new LinearLayout.LayoutParams(-1, u.dp(320));
        if (wide) tp.leftMargin = u.dp(40); else tp.topMargin = u.dp(28);
        top.addView(tr, tp);
        page.addView(top);

        // what's new: one tile per line of the changelog, colours and corners vary
        page.addView(u.label(getString(R.string.wb_whats_new)), u.top(40));
        String notes = changelog(fromVersion, version);
        android.widget.GridLayout grid = new android.widget.GridLayout(this);
        int cols = wide ? 3 : 2;
        grid.setColumnCount(cols);
        String[] lines = notes.isEmpty() ? new String[] {getString(R.string.wb_no_notes)} : notes.split("\n");
        int i = 0;
        for (String line : lines) {
            String t = line.startsWith("\u2022") ? line.substring(1).trim() : line.trim();
            if (t.isEmpty()) continue;
            int[] tone = Ui.TONES[i % Ui.TONES.length];
            boolean big = i == 0 && lines.length > 2;
            LinearLayout tile = u.column();
            tile.setPadding(u.dp(24), u.dp(22), u.dp(24), u.dp(22));
            float r1 = 32, r2 = i % 3 == 1 ? 64 : 32;
            tile.setBackground(u.round(tone[0], r2, r1, r1, i % 3 == 2 ? 64 : r1));
            tile.addView(new Ui.ShapeView(this, i % 2 == 0 ? Ui.COOKIE : Ui.CLOVER, tone[1], 8),
                    new LinearLayout.LayoutParams(u.dp(big ? 56 : 40), u.dp(big ? 56 : 40)));
            tile.addView(u.text(t, big ? 24 : 17, tone[2], big ? 600 : 480), u.top(14));
            android.widget.GridLayout.LayoutParams gp = new android.widget.GridLayout.LayoutParams(
                    android.widget.GridLayout.spec(android.widget.GridLayout.UNDEFINED),
                    android.widget.GridLayout.spec(android.widget.GridLayout.UNDEFINED, big ? Math.min(2, cols) : 1, 1f));
            gp.width = 0;
            gp.setMargins(0, 0, u.dp(12), u.dp(12));
            grid.addView(tile, gp);
            i++;
        }
        page.addView(grid, u.top(14));
        // Linux not installed yet: it can be asked for here (starts when the welcome back closes)
        if ("none".equals(LinuxApps.status(this))) {
            prefs.edit().putBoolean("linux", false).apply();   // never a 1 GB download nobody asked for
            page.addView(u.text(getString(R.string.linux_title), 24, Ui.TEXT, 600), u.top(28));
            page.addView(u.text(getString(R.string.linux_desc), 17, Ui.TEXT2, 430), u.top(6));
            linuxChoices(page);
        } else if (!LinuxApps.storeInstalled(this) && LinuxApps.systemHasStore(this)) {
            // Linux is there but without the app store (skipped in the setup): offer it, installed when this closes
            page.addView(u.label("Linux"), u.top(32));
            LinearLayout row = switchRow(R.string.linux_store, R.string.linux_store_desc, prefs.getBoolean("store_later", true),
                    on -> { prefs.edit().putBoolean("store_later", on).apply(); return true; });
            page.addView(row, u.top(12));
        }
        helloIdx = 0;
        h.postDelayed(cycleBack, 2400);
        ScrollView sv = u.scroll(page);
        sv.setBackgroundColor(Ui.BG);
        sv.setDescendantFocusability(ViewGroup.FOCUS_BEFORE_DESCENDANTS);   // no jump to a focused button
        sv.setFocusableInTouchMode(true);
        sv.post(() -> sv.scrollTo(0, 0));
        u.stagger(page, 60, 80);
        return sv;
    }

    private final Runnable cycleBack = new Runnable() {
        @Override public void run() {
            if (flow[step] != 9 || hello == null) return;
            ObjectAnimator out = ObjectAnimator.ofFloat(hello, View.ALPHA, 1f, 0f).setDuration(350);
            out.addListener(new android.animation.AnimatorListenerAdapter() {
                @Override public void onAnimationEnd(android.animation.Animator a) {
                    helloIdx = (helloIdx + 1) % HELLO_BACK.length;
                    hello.setText(HELLO_BACK[helloIdx]);
                    ObjectAnimator.ofFloat(hello, View.ALPHA, 0f, 1f).setDuration(350).start();
                }
            });
            out.start();
            h.postDelayed(this, 2200);
        }
    };

    /** Changelog lines of the versions after "from" up to "to" (assets/changelog.txt: "## x.y.z" sections). */
    private String changelog(String from, String to) {
        // sections are numbered without the channel suffix: 0.4.26E and 0.4.26 share "## 0.4.26"
        from = UpdateChecker.base(from); to = UpdateChecker.base(to);
        StringBuilder out = new StringBuilder();
        try (java.io.BufferedReader r = new java.io.BufferedReader(
                new java.io.InputStreamReader(getAssets().open("changelog.txt"), "UTF-8"))) {
            String line, ver = null;
            while ((line = r.readLine()) != null) {
                if (line.startsWith("## ")) { ver = line.substring(3).trim(); continue; }
                if (ver == null || line.trim().isEmpty()) continue;
                boolean in = UpdateChecker.compare(ver, to) <= 0
                        && (from.isEmpty() ? ver.equals(to) : UpdateChecker.compare(ver, from) > 0);
                if (in) out.append(line.startsWith("- ") ? "•  " + line.substring(2) : line).append('\n');
            }
        } catch (Exception ignored) { }
        return out.toString().trim();
    }

    /** After a system update: the welcome back screen (once per version, a few seconds after boot). */
    static void showIfUpdated(android.content.Context c) {
        if (!isProvisioned(c)) return;   // first setup in progress: it shows everything itself
        String installed = UpdateChecker.installedVersion();
        SharedPreferences p = c.getSharedPreferences("welcome", MODE_PRIVATE);
        String seen = p.getString("seen", null);
        if (installed.equals(seen)) return;
        if (installed.equals("0.1.0")) return;   // version not known yet
        // once per version: marked as seen when it opens. Before, only finishing the screen saved it, so closing it
        // (Home, Back, recents) brought it back at every restart.
        p.edit().putString("seen", installed).apply();
        c.startActivity(new Intent().setClassName(c, "com.gbos.penstatus.WelcomeBack")
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK).putExtra("from", seen == null ? "" : seen));
    }

    private View done() {
        // Linux chosen: download and install start now, while the trailer plays (the Terminal shows the progress later)
        if (!test && prefs.getBoolean("linux", false) && "none".equals(LinuxApps.status(this)))
            LinuxActivity.startInBackground(this, prefs.getBoolean("linux_store", true));
        boolean wide = getResources().getConfiguration().screenWidthDp >= 900;
        LinearLayout root = new LinearLayout(this);
        root.setOrientation(wide ? LinearLayout.HORIZONTAL : LinearLayout.VERTICAL);
        root.setBackgroundColor(Ui.BG);
        root.setPadding(u.dp(72), u.dp(56), u.dp(72), u.dp(48));
        LinearLayout col = u.column();
        ImageView ok = u.badge(R.drawable.ic_x_check, Ui.GREEN, Ui.GREEN_C, 76);
        col.addView(ok, new LinearLayout.LayoutParams(u.dp(76), u.dp(76)));
        col.addView(u.text(getString(R.string.done_title), 72, Ui.TEXT, 620), u.top(32));
        col.addView(u.text(getString(R.string.done_desc), 21, Ui.TEXT2, 430), u.top(18));
        int[][] hl = {{R.drawable.ic_x_windows, 0}, {R.drawable.ic_x_linux, 1}, {R.drawable.ic_x_pen, 2}};
        String[] hlt = {u.t("Windows like on a computer", "Finestre come su un computer"),
                u.t("Linux apps and Flathub", "App Linux e Flathub"), u.t("Pen shortcuts and Gemini", "Penna con scorciatoie e Gemini")};
        for (int i = 0; i < hl.length; i++) {
            LinearLayout r = u.rowLayout();
            int[] tone = Ui.TONES[hl[i][1]];
            r.addView(u.badge(hl[i][0], tone[0], tone[1], 40), new LinearLayout.LayoutParams(u.dp(40), u.dp(40)));
            TextView t = u.text(hlt[i], 18, Ui.TEXT2, 480);
            LinearLayout.LayoutParams p = new LinearLayout.LayoutParams(-2, -2);
            p.leftMargin = u.dp(16);
            r.addView(t, p);
            col.addView(r, u.top(i == 0 ? 34 : 12));
        }
        col.addView(new View(this), new LinearLayout.LayoutParams(1, 0, 1));
        LinearLayout btns = u.rowLayout();
        if (step > 0) btns.addView(u.button(getString(R.string.setup_back), Ui.TONAL, 64, () -> go(step - 1)));
        LinearLayout.LayoutParams fp = new LinearLayout.LayoutParams(-2, -2);
        fp.leftMargin = step > 0 ? u.dp(12) : 0;
        btns.addView(u.button(getString(R.string.setup_finish) + "   \u2192", Ui.FILLED, 64, this::next), fp);
        col.addView(btns, u.top(28));
        root.addView(col, wide ? new LinearLayout.LayoutParams(u.dp(400), -1) : new LinearLayout.LayoutParams(-1, -2));
        Trailer tr = new Trailer(this, u, 40);
        LinearLayout.LayoutParams tp = wide ? new LinearLayout.LayoutParams(0, -1, 1) : new LinearLayout.LayoutParams(-1, u.dp(360));
        if (wide) tp.leftMargin = u.dp(56); else tp.topMargin = u.dp(28);
        root.addView(tr, tp);
        ok.setScaleX(0.4f); ok.setScaleY(0.4f); ok.setAlpha(0f);
        ok.animate().scaleX(1f).scaleY(1f).alpha(1f).setStartDelay(250).setDuration(650)
                .setInterpolator(new android.view.animation.OvershootInterpolator(1.6f)).start();
        u.springIn(tr, 200);
        return root;
    }

    // ---------------------------------------------------------------- actions
    private void setLanguage(String tag) {
        LocaleList l = new LocaleList(Locale.forLanguageTag(tag));
        try {   // system language (privileged: CHANGE_CONFIGURATION + hidden-API allowlist in sysconfig)
            Class.forName("com.android.internal.app.LocalePicker").getMethod("updateLocales", LocaleList.class)
                    .invoke(null, l);
        } catch (Throwable e) {   // not allowed on this build: at least this screen in that language
            try {
                getSystemService(android.app.LocaleManager.class).setApplicationLocales(l);
            } catch (Throwable e2) {
                start(new Intent(Settings.ACTION_LOCALE_SETTINGS), 0);
            }
        }
    }

    private void finishSetup() {
        String v = UpdateChecker.installedVersion();
        if (!v.equals("0.1.0"))   // no welcome back for this version
            getSharedPreferences("welcome", MODE_PRIVATE).edit().putString("seen", v).apply();
        if (update) {
            startLinux();
            if (prefs.getBoolean("store_later", true) && !"none".equals(LinuxApps.status(this))
                    && !LinuxApps.storeInstalled(this) && LinuxApps.systemHasStore(this)) LinuxApps.installStore(this);
            finish();
            return;
        }
        if (!test) {
            try {
                Settings.Global.putInt(getContentResolver(), Settings.Global.DEVICE_PROVISIONED, 1);
                Settings.Secure.putInt(getContentResolver(), "user_setup_complete", 1);
            } catch (SecurityException ignored) { }
            disableSelf(this);
            Intent home = new Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_HOME)
                    .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK);
            startActivity(home);
            startLinux();
        }
        finish();
    }

    /** "Set up Linux" scelto: il Terminale parte subito a scaricarlo e installarlo (con l'app store se scelto). */
    private void startLinux() {
        if (!prefs.getBoolean("linux", false) || !"none".equals(LinuxApps.status(this))) return;
        startActivity(new Intent().setClassName(this, "com.gbos.penstatus.LinuxActivity").putExtra("auto_setup", true)
                .putExtra("store", prefs.getBoolean("linux_store", true)).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK));
    }

    /**
     * The panel is portrait (rotation 0 = portrait): on a fresh install the setup started upright. Turn the screen
     * landscape (user_rotation 1, as the tablet is used with the keyboard cover) unless it is already landscape, and
     * switch auto-rotate on (lying flat, the tablet keeps the current orientation).
     */
    private void landscape() {
        // auto-rotate on from the first boot (gbos-ssc, files/ota/autorotate), unless already chosen
        if (!new File(new File(getExternalFilesDir(null), "ota"), "autorotate").exists()) request("autorotate", "1");
        try {
            int r = getDisplay() == null ? 0 : getDisplay().getRotation();
            if (r == android.view.Surface.ROTATION_90 || r == android.view.Surface.ROTATION_270) return;
            Settings.System.putInt(getContentResolver(), Settings.System.ACCELEROMETER_ROTATION, 0);
            Settings.System.putInt(getContentResolver(), Settings.System.USER_ROTATION, android.view.Surface.ROTATION_90);
        } catch (Exception ignored) { }
    }

    static boolean isProvisioned(android.content.Context c) {
        return Settings.Global.getInt(c.getContentResolver(), Settings.Global.DEVICE_PROVISIONED, 0) == 1
                && Settings.Secure.getInt(c.getContentResolver(), "user_setup_complete", 0) == 1;
    }

    /** The HOME/SETUP_WIZARD activity off: from now on HOME is the launcher. */
    static void disableSelf(android.content.Context c) {
        c.getPackageManager().setComponentEnabledSetting(new ComponentName(c, SetupActivity.class),
                PackageManager.COMPONENT_ENABLED_STATE_DISABLED, PackageManager.DONT_KILL_APP);
    }

    private void start(Intent i, int req) {
        try { startActivityForResult(i, req); } catch (Exception ignored) { }
    }

    private boolean online() {
        try {
            ConnectivityManager cm = getSystemService(ConnectivityManager.class);
            Network n = cm.getActiveNetwork();
            NetworkCapabilities c = n == null ? null : cm.getNetworkCapabilities(n);
            return c != null && c.hasCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET);
        } catch (Exception e) { return false; }
    }

    private boolean hasGoogleAccount() {
        try { return AccountManager.get(this).getAccountsByType("com.google").length > 0; }
        catch (Exception e) { return false; }
    }

    private String readOta(String name, String def) {
        try {
            String v = new String(java.nio.file.Files.readAllBytes(
                    new File(new File(getExternalFilesDir(null), "ota"), name).toPath()), "UTF-8").trim();
            return v.isEmpty() ? def : v;
        } catch (Exception e) { return def; }
    }

    /** Request file for the vendor service gbos-ota (files/ota/<name>), written atomically. */
    private boolean request(String name, String value) {
        try {
            File dir = new File(getExternalFilesDir(null), "ota");
            dir.mkdirs();
            File tmp = new File(dir, name + ".tmp");
            try (FileOutputStream o = new FileOutputStream(tmp)) { o.write(value.getBytes("UTF-8")); }
            return tmp.renameTo(new File(dir, name));
        } catch (Exception e) { return false; }
    }

    // ---------------------------------------------------------------- widgets
    interface Toggle { boolean set(boolean on); }

    private LinearLayout column() {
        LinearLayout c = new LinearLayout(this);
        c.setOrientation(LinearLayout.VERTICAL);
        return c;
    }

    private LinearLayout header(int title, int desc) {
        LinearLayout col = column();
        col.addView(u.text(getString(title), 56, Ui.TEXT, 620));
        col.addView(u.text(getString(desc), 20, Ui.TEXT2, 430), margins(dp(16)));
        return col;
    }

    private TextView sectionTitle(int res) { return u.label(getString(res)); }

    private LinearLayout status(int icon, String label, boolean good) {
        LinearLayout r = u.rowLayout();
        r.setPadding(dp(22), dp(18), dp(26), dp(18));
        r.setBackground(u.round(good ? Ui.GREEN_C : Ui.S1, 28));
        r.addView(u.badge(good ? R.drawable.ic_x_check : R.drawable.ic_x_info, good ? Ui.GREEN : Ui.S3,
                good ? Ui.GREEN_C : Ui.TEXT2, 40), new LinearLayout.LayoutParams(dp(40), dp(40)));
        TextView t = u.text(label, 19, good ? Ui.ON_GREEN_C : Ui.TEXT2, 520);
        LinearLayout.LayoutParams p = new LinearLayout.LayoutParams(0, -2, 1);
        p.leftMargin = dp(16);
        r.addView(t, p);
        return r;
    }

    private LinearLayout switchRow(int title, int desc, boolean checked, Toggle onChange) {
        LinearLayout r = u.switchRow(getString(title), getString(desc), checked, onChange::set);
        r.setBackground(u.ripple(u.round(Ui.S1, 28), 0x14FFFFFF));
        return r;
    }

    private LinearLayout cardView() {
        LinearLayout c = column();
        c.setPadding(dp(26), dp(22), dp(26), dp(22));
        c.setBackground(u.round(Ui.S1, 28));
        return c;
    }

    private LinearLayout optionCard(boolean selected, View.OnClickListener l) {
        LinearLayout c = column();
        c.setPadding(dp(24), dp(24), dp(24), dp(24));
        c.setBackground(u.ripple(u.round(selected ? Ui.BLUE_C : Ui.S1, selected ? 44 : 28), 0x22A8C7FA));
        c.setClickable(true);
        c.setOnClickListener(l);
        return c;
    }

    private TextView chip(String label, boolean selected, View.OnClickListener l) {
        TextView t = u.text((selected ? "\u2713  " : "") + label, 17, selected ? Ui.ON_BLUE : Ui.TEXT2, selected ? 650 : 500);
        t.setGravity(Gravity.CENTER);
        t.setBackground(u.ripple(u.round(selected ? Ui.BLUE : Ui.S2, 24), 0x22A8C7FA));
        t.setOnClickListener(l);
        return t;
    }

    private LinearLayout wrapButton(TextView b) {
        LinearLayout w = new LinearLayout(this);
        w.addView(b);
        return w;
    }

    private TextView button(String label, boolean filled, View.OnClickListener l) {
        Ui.Btn b = u.button(label, filled ? Ui.FILLED : Ui.OUTLINED, null);
        b.setOnClickListener(l);
        return b;
    }

    private TextView text(String s, int sp, int color, String family, int style) {
        int w = style == Typeface.BOLD ? 650 : sp >= 30 ? 600 : 450;
        int c = color == TEXT ? Ui.TEXT : color == TEXT2 ? Ui.TEXT2 : color == ACCENT ? Ui.BLUE : color;
        return u.text(s, sp, c, w);
    }

    private LinearLayout.LayoutParams margins(int top) {
        LinearLayout.LayoutParams p = new LinearLayout.LayoutParams(-1, -2);
        p.topMargin = top;
        return p;
    }

    private LinearLayout.LayoutParams wrapMargins(int top) {
        LinearLayout.LayoutParams p = new LinearLayout.LayoutParams(-2, -2);
        p.topMargin = top;
        return p;
    }

    private int dp(int v) { return Math.round(v * getResources().getDisplayMetrics().density); }
}
