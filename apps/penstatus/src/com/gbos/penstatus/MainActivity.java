package com.gbos.penstatus;

import android.app.Activity;
import android.app.AlertDialog;
import android.content.Intent;
import android.content.SharedPreferences;
import android.content.res.ColorStateList;
import android.graphics.Color;
import android.graphics.Typeface;
import android.graphics.drawable.ColorDrawable;
import android.graphics.drawable.GradientDrawable;
import android.graphics.drawable.RippleDrawable;
import android.net.Uri;
import android.os.Bundle;
import android.os.Handler;
import android.os.Looper;
import android.text.format.DateUtils;
import android.text.format.Formatter;
import android.util.TypedValue;
import android.view.Gravity;
import android.view.View;
import android.view.WindowManager;
import android.widget.FrameLayout;
import android.widget.ImageView;
import android.widget.LinearLayout;
import android.widget.ProgressBar;
import android.widget.ScrollView;
import android.widget.TextView;
import java.io.File;
import java.io.FileOutputStream;
import java.nio.file.Files;
import java.util.Properties;

/**
 * System update screen in the style of the stock Googlebook OS updater, dark theme.
 * Installing: the request goes to the vendor service gbos-ota (files/ota/request), which hands it to
 * update_engine; update_engine only accepts packages signed with the project key. Progress comes
 * back in files/ota/status. The update is written to the other A/B slot while the tablet is in use.
 */
public class MainActivity extends Activity {
    static final String EXTRA_INSTALL = "install";

    // Google dark palette
    private static final int BG = 0xFF1B1B1F, TEXT = 0xFFE3E3E3, TEXT2 = 0xFFC4C7C5, ACCENT = 0xFFA8C7FA,
            ON_ACCENT = 0xFF062E6F, ERROR = 0xFFF2B8B5, DIVIDER = 0xFF3C4043, TRACK = 0xFF3C4043,
            SURFACE = 0xFF2A2B2F, SURFACE_HI = 0xFF333539, GREEN = 0xFF6DD58C, AMBER = 0xFFFFB86C, RED = 0xFFF2B8B5;

    private Ui u;
    private ImageView icon;
    private Ui.ShapeView statusShape;
    private Ui.WavyRing ring;
    private TextView pctText, pctSub, heroTitle;
    private int lastShapeColor;
    private TextView title, alert, body, meta, progressText, channelChip;
    private LinearLayout issuesBox;
    private String issuesKey;
    private TextView primary, secondary;
    private final Handler h = new Handler(Looper.getMainLooper());
    private String installedCached, patchCached;
    private static final long WAIT_MS = 60000;    // gbos-ota checks every second, but can be busy for a while
    private long requestedAt, sampleAt, sampleBytes;
    private double speed;
    private Runnable primaryAction, secondaryAction;

    @Override
    protected void onCreate(Bundle b) {
        super.onCreate(b);
        UpdateChecker.sContext = getApplicationContext();
        new File(getExternalFilesDir(null), "ota").mkdirs();          // where gbos-ota writes the version
        startForegroundService(new Intent(this, PenService.class));   // keep the helper running
        Ui.window(this);
        setContentView(build());
        refresh();
        if (getIntent().getBooleanExtra(EXTRA_INSTALL, false)) askInstall();
    }

    @Override
    protected void onNewIntent(Intent i) {
        super.onNewIntent(i);
        if (i.getBooleanExtra(EXTRA_INSTALL, false)) askInstall();
    }

    @Override protected void onResume() { super.onResume(); h.post(poll); }
    @Override protected void onPause() { super.onPause(); h.removeCallbacks(poll); }

    private File otaDir() {
        File d = new File(getExternalFilesDir(null), "ota");
        d.mkdirs();
        return d;
    }

    // ---------------------------------------------------------------- layout
    /** Left: hero card with the wavy progress ring (or a status shape); right: version, channel, issues, buttons. */
    private View build() {
        u = new Ui(this);
        boolean wide = getResources().getConfiguration().screenWidthDp >= 900;
        LinearLayout root = new LinearLayout(this);
        root.setOrientation(wide ? LinearLayout.HORIZONTAL : LinearLayout.VERTICAL);
        root.setBackgroundColor(Ui.BG);
        root.setPadding(u.dp(40), u.dp(36), u.dp(40), u.dp(32));

        // hero
        LinearLayout hero = u.column();
        hero.setGravity(Gravity.CENTER_HORIZONTAL);
        hero.setPadding(u.dp(32), u.dp(28), u.dp(32), u.dp(32));
        hero.setBackground(u.round(Ui.S1, 44));
        channelChip = u.chip("", Ui.GREEN_C, Ui.ON_GREEN_C);
        channelChip.setOnClickListener(v -> askChannel());
        LinearLayout.LayoutParams chp = new LinearLayout.LayoutParams(-2, -2);
        chp.gravity = Gravity.START;
        hero.addView(channelChip, chp);
        FrameLayout dial = new FrameLayout(this);
        statusShape = new Ui.ShapeView(this, Ui.COOKIE, Ui.GREEN_C, 10);
        FrameLayout.LayoutParams sp = new FrameLayout.LayoutParams(u.dp(200), u.dp(200), Gravity.CENTER);
        dial.addView(statusShape, sp);
        icon = new ImageView(this);
        dial.addView(icon, new FrameLayout.LayoutParams(u.dp(72), u.dp(72), Gravity.CENTER));
        ring = new Ui.WavyRing(this, 9);
        dial.addView(ring, new FrameLayout.LayoutParams(u.dp(280), u.dp(280), Gravity.CENTER));
        LinearLayout pct = u.column();
        pct.setGravity(Gravity.CENTER);
        pctText = u.text("", 72, Ui.TEXT, 700);
        pctText.setGravity(Gravity.CENTER);
        pct.addView(pctText, new LinearLayout.LayoutParams(-2, -2));
        pctSub = u.text("", 16, Ui.TEXT3, 450);
        pctSub.setGravity(Gravity.CENTER);
        pct.addView(pctSub, new LinearLayout.LayoutParams(-2, -2));
        dial.addView(pct, new FrameLayout.LayoutParams(-2, -2, Gravity.CENTER));
        hero.addView(dial, new LinearLayout.LayoutParams(u.dp(290), u.dp(290)));
        heroTitle = u.text("", 30, Ui.TEXT, 620);
        heroTitle.setGravity(Gravity.CENTER);
        hero.addView(heroTitle, u.top(12));
        progressText = u.text("", 16, Ui.TEXT2, 430);
        progressText.setGravity(Gravity.CENTER);
        hero.addView(progressText, u.top(8));
        if (wide) root.addView(hero, new LinearLayout.LayoutParams(u.dp(440), -1));
        else root.addView(hero, new LinearLayout.LayoutParams(-1, -2));

        // details
        LinearLayout col = u.column();
        col.addView(u.text("System update", 17, Ui.TEXT3, 500));
        title = u.text("", 48, Ui.TEXT, 620);
        col.addView(title, u.top(6));
        alert = u.text("", 17, Ui.CORAL, 520);
        col.addView(alert, u.top(12));
        body = u.text("", 18, Ui.TEXT2, 430);
        col.addView(body, u.top(12));
        issuesBox = u.column();
        col.addView(issuesBox, u.top(10));
        meta = u.text("", 15, Ui.TEXT3, 430);
        col.addView(meta, u.top(24));
        ScrollView sv = u.scroll(col);
        LinearLayout right = u.column();
        right.addView(sv, new LinearLayout.LayoutParams(-1, 0, 1));
        LinearLayout buttons = u.rowLayout();
        buttons.setGravity(Gravity.END | Gravity.CENTER_VERTICAL);
        secondary = u.button("", Ui.TONAL, () -> { if (secondaryAction != null) secondaryAction.run(); });
        buttons.addView(secondary);
        primary = u.button("", Ui.FILLED, () -> { if (primaryAction != null) primaryAction.run(); });
        LinearLayout.LayoutParams bp = new LinearLayout.LayoutParams(-2, -2);
        bp.leftMargin = u.dp(12);
        buttons.addView(primary, bp);
        right.addView(buttons, u.top(16));
        LinearLayout.LayoutParams rp = wide ? new LinearLayout.LayoutParams(0, -1, 1) : new LinearLayout.LayoutParams(-1, 0, 1);
        if (wide) rp.leftMargin = u.dp(44); else rp.topMargin = u.dp(24);
        root.addView(right, rp);
        u.springIn(hero, 0);
        u.springIn(right, 90);
        return root;
    }

    /** Hero state: a turning shape with an icon (idle states) or the wavy ring with the percentage (installing). */
    private void heroState(boolean working, float[] shape, int shapeColor, int iconRes, int iconColor) {
        ring.setVisibility(working ? View.VISIBLE : View.GONE);
        pctText.setVisibility(working ? View.VISIBLE : View.GONE);
        pctSub.setVisibility(working ? View.VISIBLE : View.GONE);
        statusShape.setVisibility(working ? View.GONE : View.VISIBLE);
        icon.setVisibility(working ? View.GONE : View.VISIBLE);
        if (!working && (shapeColor != lastShapeColor)) { statusShape.morphTo(shape, shapeColor); lastShapeColor = shapeColor; }
        icon.setImageResource(iconRes);
        icon.setImageTintList(ColorStateList.valueOf(iconColor));
    }

    // ---------------------------------------------------------------- state
    private Properties status() {
        Properties s = new Properties();
        File f = new File(otaDir(), "status");
        try (java.io.InputStream in = Files.newInputStream(f.toPath())) { s.load(in); } catch (Exception ignored) { }
        return s;
    }

    private static String prop(String name) {
        try {
            Process p = Runtime.getRuntime().exec(new String[] {"/system/bin/getprop", name});
            String v = new String(p.getInputStream().readAllBytes()).trim();
            p.waitFor();
            return v;
        } catch (Exception e) { return ""; }
    }

    private void refresh() {
        SharedPreferences s = getSharedPreferences("updates", MODE_PRIVATE);
        // getprop runs a process: once per screen, not every second on the UI thread (it made scrolling stutter)
        if (installedCached == null) installedCached = UpdateChecker.installedVersion();
        if (patchCached == null) patchCached = prop("ro.build.version.security_patch");
        String installed = installedCached, latest = s.getString("latest", null);
        String err = s.getString("error", null), n = s.getString("notes", "");
        long when = s.getLong("checked", 0), size = useInc(s) ? s.getLong("ota_inc_size", 0) : s.getLong("ota_size", 0);
        boolean newer = latest != null && UpdateChecker.compare(latest, installed) > 0;
        boolean canOta = s.getString("ota_request", null) != null;

        Properties st = status();
        String ota = st.getProperty("state", "");
        boolean pending = new File(otaDir(), "request").exists()
                || (requestedAt > 0 && ota.isEmpty() && System.currentTimeMillis() - requestedAt < WAIT_MS);
        boolean working = pending || ota.equals("starting") || ota.equals("downloading") || ota.equals("verifying");
        int pc = 0;
        try { pc = Integer.parseInt(st.getProperty("progress", "0").trim()); } catch (Exception ignored) { }

        String patch = patchCached;
        StringBuilder m = new StringBuilder("Googlebook OS " + installed + " for Xiaomi Pad 5 (nabu)");
        if (!patch.isEmpty()) m.append("\nAndroid security update: ").append(patch);
        if (when > 0) m.append("\nLast checked for update: ").append(DateUtils.getRelativeTimeSpanString(when));

        String whatsNew = n.isEmpty() ? "This update brings the latest fixes and improvements for your tablet."
                : n + ".";
        String ch = UpdateChecker.channel(this);
        channelChip.setText(UpdateChecker.channelName(ch));
        int[] tone = channelTone(ch);
        channelChip.setTextColor(tone[1]);
        channelChip.setBackground(u.round(tone[0], 100));
        int issuesMode = 0;     // 0 none, 1 known problems + fixes of the offered version, 2 problems of this version
        alert.setVisibility(View.GONE);
        progressText.setVisibility(View.GONE);
        secondary.setVisibility(View.GONE);
        primary.setVisibility(View.VISIBLE);
        getWindow().clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON);

        if (working) {
            heroState(true, Ui.COOKIE, Ui.BLUE_C, R.drawable.ic_x_update, Ui.BLUE);
            title.setText("Installing system update");
            heroTitle.setText(ota.equals("verifying") ? "Finishing…" : "Downloading");
            body.setText(whatsNew);
            ring.setIndeterminate(!ota.equals("downloading") || pc == 0);
            ring.setProgress(pc / 100f);
            pctText.setText(ring.getVisibility() == View.VISIBLE && pc > 0 ? pc + "%" : "");
            pctSub.setText("");
            progressText.setVisibility(View.VISIBLE);
            long done = parse(st.getProperty("downloaded")), total = parse(st.getProperty("total"));
            if (total <= 0) total = size;
            if (ota.equals("downloading") && total > 0) {
                pc = (int) Math.min(100, done * 100 / total);
                ring.setIndeterminate(false);
                ring.setProgress(pc / 100f);
                pctText.setText(pc + "%");
                pctSub.setText(Formatter.formatShortFileSize(this, done) + " / " + Formatter.formatShortFileSize(this, total));
                long now = System.currentTimeMillis();         // speed over the last ~10 s, for the time left
                if (sampleAt == 0 || done < sampleBytes) { sampleAt = now; sampleBytes = done; }
                else if (now - sampleAt > 10000) { speed = (done - sampleBytes) * 1000.0 / (now - sampleAt);
                    sampleAt = now; sampleBytes = done; }
                String left = speed > 0 ? " · about " + minutes((total - done) / speed) + " left" : "";
                if (parse(st.getProperty("retries")) > 0) left += "\nThe connection dropped: resuming the download…";
                progressText.setText("Downloading and installing… " + pc + "%\n"
                        + Formatter.formatShortFileSize(this, done) + " of "
                        + Formatter.formatShortFileSize(this, total) + left);
            } else
            progressText.setText(ota.equals("verifying") ? "Finishing installation…"
                    : pending || ota.equals("starting") ? "Starting…"
                    : "Downloading and installing… " + pc + "%");
            m.insert(0, "You can keep using your tablet while the update installs.\n\n");
            primary.setVisibility(View.GONE);
            getWindow().addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON);
        } else if (ota.equals("done") && latest != null && (s.contains("installing")
                ? installed.equals(s.getString("installing", ""))          // also right when going back
                : UpdateChecker.compare(latest, installed) <= 0)) {
            new File(otaDir(), "status").delete();      // already restarted into the new version
            refresh();
            return;
        } else if (ota.equals("done")) {
            heroState(false, Ui.FLOWER, Ui.GREEN, R.drawable.ic_x_restart, Ui.GREEN_C);
            heroTitle.setText("Ready to restart");
            title.setText("Restart to finish installing");
            String target = s.getString("installing", latest);
            body.setText("Googlebook OS " + target + " is installed. Your tablet will restart into this "
                    + "version; the first start takes a little longer.");
            set(primary, "Restart now", this::askRestart);
        } else if (ota.equals("error")) {
            // next attempt of this version: full package, but only when the incremental itself could not be
            // installed (e.g. a modified partition). A dropped connection is retried as incremental: before,
            // a network error made the next attempt download the full 2.9 GB.
            if (s.getBoolean("last_inc", false) && useInc(s)
                    && st.getProperty("error", "").startsWith("The installation failed"))
                s.edit().putString("inc_failed_for", s.getString("latest", "")).apply();
            heroState(false, Ui.BURST, Ui.CORAL, R.drawable.ic_x_warn, Ui.CORAL_C);
            heroTitle.setText("Something went wrong");
            title.setText("System update available");
            alert.setVisibility(View.VISIBLE);
            alert.setText("Something went wrong (" + st.getProperty("error", "unknown error")
                    + "). Nothing was changed. Try again.");
            body.setText(whatsNew);
            set(primary, "Try again", this::askInstall);
        } else if (newer) {
            heroState(false, Ui.BURST, Ui.YELLOW, R.drawable.ic_x_update, Ui.YELLOW_C);
            heroTitle.setText("Googlebook OS " + latest);
            title.setText("System update available");
            body.setText(whatsNew);
            issuesMode = 1;
            m.insert(0, "Googlebook OS " + latest
                    + (size > 0 ? " · " + Formatter.formatShortFileSize(this, size) : "") + "\n\n");
            set(primary, canOta ? "Download and install" : "How to install", this::askInstall);
            set(secondary, "Check for update", this::checkNow);
        } else if (latest == null && err != null && err.startsWith("Nothing published")) {
            heroState(false, Ui.SOFT, Ui.S3, R.drawable.ic_x_info, Ui.TEXT2);
            heroTitle.setText(UpdateChecker.channelName(ch));
            title.setText("No versions in this channel yet");
            body.setText(err + ". You'll be notified when one is available, or choose another channel.");
            set(primary, "Check for update", this::checkNow);
        } else if (latest == null && err != null) {
            heroState(false, Ui.BURST, Ui.CORAL, R.drawable.ic_x_wifi, Ui.CORAL_C);
            heroTitle.setText("Offline?");
            title.setText("Couldn't check for updates");
            alert.setVisibility(View.VISIBLE);
            alert.setText(err + ". Check your internet connection and try again.");
            body.setText("");
            set(primary, "Try again", this::checkNow);
        } else if (latest != null && UpdateChecker.compare(latest, installed) < 0 && canOta) {
            // the chosen channel offers an OLDER version (e.g. Stable 0.4.22 while 0.4.26NT is installed)
            String chName = UpdateChecker.channelName(ch);
            heroState(false, Ui.CLOVER, Ui.PURPLE, R.drawable.ic_x_sparkle_fill, Ui.PURPLE_C);
            heroTitle.setText("Googlebook OS " + installed);
            title.setText("You're ahead of the " + chName + " channel");
            body.setText("Googlebook OS " + installed + " is newer than the latest " + chName + " version ("
                    + latest + "). You'll get the next " + chName + " version automatically when it's released.\n\n"
                    + "You can also go back to " + latest + " now: your apps and files are kept.");
            issuesMode = 2;
            set(primary, "Check for update", this::checkNow);
            set(secondary, "Go back to " + latest, this::askInstall);
        } else {
            heroState(false, Ui.COOKIE, Ui.GREEN, R.drawable.ic_x_check, Ui.GREEN_C);
            heroTitle.setText("Googlebook OS " + installed);
            title.setText("Your system is up to date");
            boolean same = latest != null && latest.equals(installed);   // the issues list is about this version
            body.setText(latest == null ? "Check for the latest version of Googlebook OS for your tablet." : "");
            if (same) issuesMode = 2;
            set(primary, "Check for update", this::checkNow);
        }
        String key = issuesMode + s.getString("issues", "") + s.getString("fixed", "");
        if (!key.equals(issuesKey)) {              // refresh() runs every second: rebuild only when it changes
            issuesKey = key;
            issuesBox.removeAllViews();
            if (issuesMode > 0) fillIssues(s, issuesMode == 1);
        }
        issuesBox.setVisibility(issuesBox.getChildCount() > 0 ? View.VISIBLE : View.GONE);
        body.setVisibility(body.length() > 0 ? View.VISIBLE : View.GONE);
        meta.setText(m);
    }

    private final Runnable poll = new Runnable() {
        @Override public void run() { refresh(); h.postDelayed(this, 1000); }
    };

    // ---------------------------------------------------------------- actions
    private void checkNow() {
        primary.setEnabled(false);
        primary.setText("Checking…");
        new Thread(() -> {
            UpdateChecker.check(this);
            runOnUiThread(() -> { primary.setEnabled(true); refresh(); });
        }).start();
    }

    private void askInstall() {
        SharedPreferences s = getSharedPreferences("updates", MODE_PRIVATE);
        String latest = s.getString("latest", ""), req = s.getString("ota_request", null);
        if (req == null) { showPcInstall(latest); return; }
        long size = s.getLong("ota_size", 0);
        if (useInc(s)) { req = s.getString("ota_request_inc", req); size = s.getLong("ota_inc_size", size); }
        s.edit().putBoolean("last_inc", useInc(s)).putString("installing", latest).apply();
        final String chosen = req;
        String ch = s.getString("latest_channel", "stable");
        String warn = ch.equals("untested") ? "This version has NOT been tested yet: it may not start or may "
                + "have serious problems. Install it only if you can reinstall the tablet from a computer.\n\n"
                : ch.equals("experimental") ? "This is an experimental version: it was tested briefly and may "
                + "still have problems.\n\n" : "";
        boolean back = UpdateChecker.compare(latest, installedCached == null ? UpdateChecker.installedVersion()
                : installedCached) < 0;
        if (back) warn = "This installs an OLDER version than the one you have. Your apps and files are kept, but "
                + "features and fixes added after " + latest + " are removed.\n\n" + warn;
        u.dialog((back ? "Go back to Googlebook OS " : "Install Googlebook OS ") + latest + "?",
                warn + "The update (" + Formatter.formatShortFileSize(this, size) + ") is downloaded and "
                        + "installed in the background. You can keep using your tablet; when it's ready you'll "
                        + "be asked to restart.\n\nUse Wi-Fi and keep the tablet charging. Your apps and "
                        + "files are kept." + issuesText(s, true),
                "Download and install", () -> startInstall(chosen), "Cancel", null);
    }

    private void startInstall(String req) {
        try {
            File dir = otaDir(), tmp = new File(dir, "request.tmp");
            new File(dir, "status").delete();
            try (FileOutputStream o = new FileOutputStream(tmp)) { o.write(req.getBytes("UTF-8")); }
            if (!tmp.renameTo(new File(dir, "request"))) throw new java.io.IOException("rename");
            requestedAt = System.currentTimeMillis();
            h.postDelayed(() -> {          // the installer service didn't pick it up (busy or stuck)
                if (new File(otaDir(), "request").exists()) {
                    new File(otaDir(), "request").delete();
                    requestedAt = 0;
                    dialog().setTitle("The update didn't start")
                            .setMessage("The system updater didn't respond. Restart the tablet and try again.")
                            .setPositiveButton("OK", null).show();
                    refresh();
                }
            }, WAIT_MS);
            refresh();
        } catch (Exception e) {
            dialog().setMessage("Could not start the update: " + e.getMessage())
                    .setPositiveButton("OK", null).show();
        }
    }

    private void askRestart() {
        u.dialog("Restart now?", "Your tablet restarts into the new version. Save your work first.", "Restart", () -> {
            try { new File(otaDir(), "reboot").createNewFile(); } catch (Exception ignored) { }
        }, "Later", null);
    }

    private void showPcInstall(String latest) {
        dialog().setTitle("Install Googlebook OS " + latest)
                .setMessage("This version can't install updates by itself yet, so this one is installed from "
                        + "a computer (your apps and files are kept):\n\n"
                        + "1. On a PC with Chrome or Edge, download both zip files of version " + latest
                        + " from the release page and extract them into the same folder.\n"
                        + "2. Open installer.html, choose Update and follow the steps.\n\n"
                        + "After that, future updates install directly from the tablet.")
                .setPositiveButton("Open release page", (d, w) ->
                        startActivity(new Intent(Intent.ACTION_VIEW, Uri.parse(UpdateChecker.RELEASES))))
                .setNegativeButton("Close", null)
                .show();
    }

    /** Channel sheet: dark rounded card, one card per channel with its coloured badge; the current one outlined. */
    private void askChannel() {
        String cur = UpdateChecker.channel(this);
        android.app.Dialog d = new android.app.Dialog(this);
        d.requestWindowFeature(android.view.Window.FEATURE_NO_TITLE);
        LinearLayout box = new LinearLayout(this);
        box.setOrientation(LinearLayout.VERTICAL);
        box.setPadding(dp(28), dp(28), dp(28), dp(20));
        GradientDrawable bg = new GradientDrawable();
        bg.setCornerRadius(dp(28));
        bg.setColor(SURFACE);
        box.setBackground(bg);
        TextView h = text(24, TEXT, "google-sans", Typeface.NORMAL);
        h.setText("Update channel");
        box.addView(h);
        TextView sub = text(14, TEXT2, "google-sans-text", Typeface.NORMAL);
        sub.setText("Choose which versions of Googlebook OS this tablet receives. You can change it at any time: "
                + "updates stay small, even when you switch.");
        sub.setLineSpacing(0, 1.2f);
        box.addView(sub, margins(dp(8)));
        String[][] opts = {
            {"stable", "Tested versions. Recommended for everyday use."},
            {"experimental", "New fixes and features, tried briefly by the developer. May still have known problems."},
            {"untested", "Built minutes ago, never tried on a tablet. Only if you can reinstall it from a computer."},
        };
        for (String[] o : opts) {
            boolean selected = o[0].equals(cur);
            LinearLayout card = new LinearLayout(this);
            card.setOrientation(LinearLayout.VERTICAL);
            card.setPadding(dp(20), dp(16), dp(20), dp(16));
            card.setBackground(pill(selected ? SURFACE_HI : Color.TRANSPARENT, selected ? ACCENT : DIVIDER, dp(20)));
            card.setClickable(true);
            card.setFocusable(true);
            LinearLayout top = new LinearLayout(this);
            top.setGravity(Gravity.CENTER_VERTICAL);
            TextView name = text(17, TEXT, "google-sans", Typeface.NORMAL);
            name.setText(o[0].equals("stable") ? "Stable" : o[0].equals("experimental") ? "Experimental" : "Not tested");
            top.addView(name, new LinearLayout.LayoutParams(0, -2, 1));
            String tag = o[0].equals("stable") ? "x.y.z" : o[0].equals("experimental") ? "E" : "NT";
            top.addView(chip(tag, channelColor(o[0])));
            if (selected) {
                TextView ok = text(18, ACCENT, "google-sans", Typeface.BOLD);
                ok.setText("✓");
                LinearLayout.LayoutParams op = new LinearLayout.LayoutParams(-2, -2);
                op.leftMargin = dp(12);
                top.addView(ok, op);
            }
            card.addView(top);
            TextView desc = text(14, TEXT2, "google-sans-text", Typeface.NORMAL);
            desc.setText(o[1]);
            desc.setLineSpacing(0, 1.2f);
            card.addView(desc, margins(dp(4)));
            card.setOnClickListener(v -> {
                d.dismiss();
                if (o[0].equals(cur)) return;
                getSharedPreferences("updates", MODE_PRIVATE).edit().putString("channel", o[0])
                        .remove("latest").remove("ota_request").remove("ota_request_inc").apply();
                refresh();
                checkNow();
            });
            box.addView(card, margins(dp(12)));
        }
        LinearLayout btns = new LinearLayout(this);
        btns.setGravity(Gravity.END);
        TextView cancel = button(false);
        cancel.setText("Cancel");
        cancel.setOnClickListener(v -> d.dismiss());
        btns.addView(cancel);
        box.addView(btns, margins(dp(16)));
        ScrollView sv = new ScrollView(this);
        sv.addView(box);
        d.setContentView(sv);
        android.view.Window w = d.getWindow();
        if (w != null) {
            w.setBackgroundDrawable(new ColorDrawable(Color.TRANSPARENT));
            w.setLayout(Math.min(dp(560), getResources().getDisplayMetrics().widthPixels - dp(32)), -2);
        }
        d.show();
    }

    /** {container, on container} of a channel badge. */
    private static int[] channelTone(String ch) {
        return ch.equals("untested") ? new int[] {Ui.CORAL_C, Ui.ON_CORAL_C}
                : ch.equals("experimental") ? new int[] {Ui.YELLOW_C, Ui.ON_YELLOW_C} : new int[] {Ui.GREEN_C, Ui.ON_GREEN_C};
    }

    private static int channelColor(String ch) {
        return ch.equals("untested") ? RED : ch.equals("experimental") ? AMBER : GREEN;
    }

    /** Grouped rows "[Serious] Standby · The tablet may restart…" under the update text. */
    private LinearLayout curGroup;

    private void fillIssues(SharedPreferences s, boolean withFixed) {
        issuesBox.removeAllViews();
        try {
            org.json.JSONArray fixed = new org.json.JSONArray(s.getString("fixed", "[]"));
            org.json.JSONArray is = new org.json.JSONArray(s.getString("issues", "[]"));
            if (withFixed && fixed.length() > 0) {
                issuesHeader("Fixed in this version");
                for (int i = 0; i < fixed.length(); i++) issueRow("Fixed", Ui.GREEN_C, Ui.ON_GREEN_C, fixed.getJSONObject(i));
                u.regroup(curGroup);
            }
            if (is.length() > 0) {
                issuesHeader("Known problems in this version");
                for (int i = 0; i < is.length(); i++) {
                    org.json.JSONObject o = is.getJSONObject(i);
                    String sev = o.optString("severity", "minor");
                    issueRow(sev.equals("critical") ? "Serious" : sev.equals("major") ? "Important" : "Minor",
                            sev.equals("critical") ? Ui.CORAL_C : sev.equals("major") ? Ui.YELLOW_C : Ui.S3,
                            sev.equals("critical") ? Ui.ON_CORAL_C : sev.equals("major") ? Ui.ON_YELLOW_C : Ui.TEXT2, o);
                }
                u.regroup(curGroup);
            }
        } catch (Exception ignored) { }
    }

    private void issuesHeader(String t) {
        TextView h = u.label(t);
        h.setPadding(u.dp(8), 0, 0, 0);
        issuesBox.addView(h, u.top(22));
        curGroup = u.group();
        issuesBox.addView(curGroup, u.top(10));
    }

    private void issueRow(String label, int bg, int fg, org.json.JSONObject o) {
        LinearLayout row = new LinearLayout(this);
        row.setGravity(Gravity.TOP);
        row.setPadding(u.dp(22), u.dp(18), u.dp(22), u.dp(18));
        TextView c = u.chip(label, bg, fg);
        c.setMinWidth(u.dp(96));
        c.setGravity(Gravity.CENTER);
        row.addView(c, new LinearLayout.LayoutParams(-2, -2));
        String area = o.optString("area"), wa = o.optString("workaround");
        TextView t = u.text((area.isEmpty() ? "" : area + " · ") + o.optString("title")
                + (wa.isEmpty() ? "" : "\n" + Character.toUpperCase(wa.charAt(0)) + wa.substring(1)), 17, Ui.TEXT, 450);
        LinearLayout.LayoutParams tp = new LinearLayout.LayoutParams(0, -2, 1);
        tp.leftMargin = u.dp(16);
        row.addView(t, tp);
        curGroup.addView(row, new LinearLayout.LayoutParams(-1, -2));
    }

    /** Small rounded badge with a tinted background. */
    private TextView chip(String label, int color) {
        TextView t = text(12, color, "google-sans", Typeface.BOLD);
        t.setText(label);
        t.setPadding(dp(10), dp(3), dp(10), dp(3));
        tintChip(t, color);
        return t;
    }

    private void tintChip(TextView t, int color) {
        t.setTextColor(color);
        GradientDrawable g = new GradientDrawable();
        g.setCornerRadius(dp(100));
        g.setColor((color & 0x00FFFFFF) | 0x2E000000);
        t.setBackground(g);
    }

    private android.graphics.drawable.Drawable pill(int fill, int stroke) { return pill(fill, stroke, dp(100)); }

    private android.graphics.drawable.Drawable pill(int fill, int stroke, int radius) {
        GradientDrawable shape = new GradientDrawable();
        shape.setCornerRadius(radius);
        shape.setColor(fill);
        shape.setStroke(dp(1), stroke);
        GradientDrawable mask = new GradientDrawable();
        mask.setCornerRadius(radius);
        mask.setColor(Color.WHITE);
        return new RippleDrawable(ColorStateList.valueOf(0x22A8C7FA), shape, mask);
    }

    /** Known issues (and fixes) of the version offered by the channel, from its signed pointer. */
    private static String issuesText(SharedPreferences s, boolean withFixed) {
        StringBuilder t = new StringBuilder();
        try {
            org.json.JSONArray fixed = new org.json.JSONArray(s.getString("fixed", "[]"));
            if (withFixed && fixed.length() > 0) {
                t.append("\n\nFixed problems:");
                for (int i = 0; i < fixed.length(); i++) t.append("\n•  ").append(fixed.getJSONObject(i).optString("title"));
            }
            org.json.JSONArray is = new org.json.JSONArray(s.getString("issues", "[]"));
            if (is.length() > 0) {
                t.append("\n\nKnown problems in this version:");
                for (int i = 0; i < is.length(); i++) {
                    org.json.JSONObject o = is.getJSONObject(i);
                    String sev = o.optString("severity", "minor");
                    t.append("\n•  ").append(sev.equals("critical") ? "Serious" : sev.equals("major") ? "Important" : "Minor")
                     .append(o.optString("area").isEmpty() ? "" : " · " + o.optString("area"))
                     .append(": ").append(o.optString("title"));
                    if (!o.optString("workaround").isEmpty()) t.append(" (").append(o.optString("workaround")).append(")");
                }
            }
        } catch (Exception ignored) { }
        return t.toString();
    }

    // ---------------------------------------------------------------- helpers
    /** Incremental package: only if published for the installed version and not already failed once. */
    private static boolean useInc(SharedPreferences s) {
        // per version: before, one failed incremental made every later update download the full 2.8 GB
        return s.getString("ota_request_inc", null) != null
                && !s.getString("latest", "").equals(s.getString("inc_failed_for", null));
    }

    private static long parse(String v) {
        try { return Long.parseLong(v.trim()); } catch (Exception e) { return 0; }
    }

    private static String minutes(double seconds) {
        long m = Math.max(1, Math.round(seconds / 60));
        return m == 1 ? "1 minute" : m + " minutes";
    }

    private AlertDialog.Builder dialog() {
        return new AlertDialog.Builder(this, android.R.style.Theme_DeviceDefault_Dialog_Alert);
    }

    private void set(TextView b, String label, Runnable action) {
        b.setText(label);
        b.setVisibility(View.VISIBLE);
        if (b == primary) primaryAction = action; else secondaryAction = action;
    }

    private TextView button(boolean filled) {
        TextView t = text(15, filled ? ON_ACCENT : ACCENT, "google-sans", Typeface.BOLD);
        t.setPadding(dp(24), dp(10), dp(24), dp(10));
        t.setGravity(Gravity.CENTER);
        t.setMinHeight(dp(40));
        GradientDrawable shape = new GradientDrawable();
        shape.setCornerRadius(dp(100));
        shape.setColor(filled ? ACCENT : Color.TRANSPARENT);
        GradientDrawable mask = new GradientDrawable();
        mask.setCornerRadius(dp(100));
        mask.setColor(Color.WHITE);
        t.setBackground(new RippleDrawable(ColorStateList.valueOf(filled ? 0x33062E6F : 0x33A8C7FA), shape, mask));
        t.setClickable(true);
        t.setFocusable(true);
        return t;
    }

    private TextView text(int sp, int color, String family, int style) {
        TextView t = new TextView(this);
        t.setTextSize(TypedValue.COMPLEX_UNIT_SP, sp);
        t.setTextColor(color);
        t.setTypeface(Typeface.create(family, style));
        return t;
    }

    private LinearLayout.LayoutParams margins(int top) {
        LinearLayout.LayoutParams p = new LinearLayout.LayoutParams(-1, -2);
        p.topMargin = top;
        return p;
    }

    private int dp(int v) {
        return Math.round(v * getResources().getDisplayMetrics().density);
    }
}
