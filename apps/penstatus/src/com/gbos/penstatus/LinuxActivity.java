package com.gbos.penstatus;

import android.app.Activity;
import android.content.res.ColorStateList;
import android.graphics.Color;
import android.graphics.Typeface;
import android.graphics.drawable.ColorDrawable;
import android.graphics.drawable.GradientDrawable;
import android.graphics.drawable.RippleDrawable;
import android.os.Bundle;
import android.os.Handler;
import android.os.Looper;
import android.util.Base64;
import android.util.TypedValue;
import android.view.Gravity;
import android.view.View;
import android.view.ViewGroup;
import android.view.WindowManager;
import android.webkit.HttpAuthHandler;
import android.webkit.WebSettings;
import android.webkit.WebView;
import android.webkit.WebViewClient;
import android.widget.FrameLayout;
import android.widget.LinearLayout;
import android.widget.ProgressBar;
import android.widget.TextView;
import java.io.File;
import java.io.FileOutputStream;
import java.io.InputStream;
import java.net.HttpURLConnection;
import java.net.URL;
import java.security.MessageDigest;
import java.util.Properties;
import org.json.JSONObject;

/**
 * Terminale Linux: Debian in un contenitore (gbos-linux, servizio di sistema) con ttyd su 127.0.0.1:7681.
 *
 * Il Terminale di Googlebook usa una macchina virtuale, impossibile sul Pad 5 (kernel avviato in EL1, niente KVM).
 * Flusso: linux.json firmato dal server degli aggiornamenti -> archivio Debian scaricato e verificato (SHA-256) ->
 * files/ota/linux_cmd = install (lo esegue gbos-ota come root) -> start -> WebView sul terminale (credenziali dal
 * file files/ota/linux_token, scritto dal servizio a ogni avvio). Stato del servizio in files/ota/linux_status.
 */
public class LinuxActivity extends Activity {
    private static final int BG = 0xFF131314, CARD = 0xFF1F1F1F, TEXT = 0xFFE3E3E3, TEXT2 = 0xFFC4C7C5,
            ACCENT = 0xFFA8C7FA, ON_ACCENT = 0xFF062E6F, TRACK = 0xFF3C4043, ERROR = 0xFFF2B8B5;
    private static final String TERMINAL = "http://127.0.0.1:7681/";

    private final Handler h = new Handler(Looper.getMainLooper());
    private FrameLayout frame;
    private WebView web;
    private TextView title, desc;
    private ProgressBar bar;
    private TextView action;
    private volatile String downloadState = null;   // non null mentre l'app scarica: testo da mostrare
    private volatile int downloadPct = -1;
    private boolean startRequested;
    private String shown = "";

    @Override
    protected void onCreate(Bundle b) {
        super.onCreate(b);
        getWindow().setBackgroundDrawable(new ColorDrawable(BG));
        getWindow().setStatusBarColor(BG);
        getWindow().setNavigationBarColor(BG);
        getWindow().setSoftInputMode(WindowManager.LayoutParams.SOFT_INPUT_ADJUST_RESIZE);
        frame = new FrameLayout(this);
        frame.setBackgroundColor(BG);
        frame.addView(statusPanel(), new FrameLayout.LayoutParams(-1, -1));
        setContentView(frame);
        if (getIntent().getBooleanExtra("start_x11", false)) startDisplay();
        if (getIntent().getBooleanExtra("auto_setup", false)
                && readOta("linux_status", "none").equals("none")) beginSetup();
    }

    @Override
    protected void onNewIntent(android.content.Intent i) {
        super.onNewIntent(i);
        if (i.getBooleanExtra("start_x11", false)) startDisplay();
    }

    @Override protected void onResume() {
        super.onResume(); h.post(poll);
        // icone delle app Linux: le aggiorna gbos-linux (LinuxApps$Changed) quando il catalogo cambia
    }
    @Override protected void onPause() { super.onPause(); h.removeCallbacks(poll); }

    @Override
    public void onBackPressed() {
        if (web != null && web.getVisibility() == View.VISIBLE) moveTaskToBack(true);   // il terminale resta aperto
        else super.onBackPressed();
    }

    // ---------------------------------------------------------------- stato
    private final Runnable poll = new Runnable() {
        @Override public void run() {
            update();
            h.postDelayed(this, 1000);
        }
    };

    private void update() {
        String st = readOta("linux_status", "none");
        if (!DOWNLOADING.get()) downloadState = null;          // finished (here or in the background)
        if (downloadState != null && LinuxProgress.downloadPct <= 0) {   // still checking the server
            show("download", getString(R.string.linux_term_downloading), downloadState, downloadPct, null, null);
            return;
        }
        if (DOWNLOADING.get() && LinuxProgress.downloadPct >= 0) {   // download running (from here, the setup or another window)
            show("download", getString(R.string.linux_term_downloading), LinuxProgress.downloadPct + "%",
                    LinuxProgress.downloadPct, null, null);
            return;
        }
        if (st.equals("running")) {
            openTerminal();
            return;
        }
        if (st.equals("installing")) {
            LinuxProgress.watch(this);
            Object[] p = LinuxProgress.read(this);
            int pct = (Integer) p[0];
            show("installing", getString(R.string.linux_term_installing), p[1] + (pct >= 0 ? " · " + pct + "%" : "")
                    + "\n" + getString(R.string.linux_term_installing_desc), pct < 0 ? -2 : pct, null, null);
        } else if (st.equals("ready")) {
            if (!startRequested) { startRequested = request("linux_cmd", "start"); }
            show("starting", getString(R.string.linux_term_starting), getString(R.string.linux_term_starting_desc),
                    -2, null, null);
        } else if (st.startsWith("error")) {
            show("error:" + st, getString(R.string.linux_term_error), getString(R.string.linux_term_error_desc) + " (" + st
                    + ")", -1, getString(R.string.linux_term_retry), v -> beginSetup());
        } else {
            show("none", getString(R.string.linux_title), getString(R.string.linux_term_setup_desc), -1,
                    getString(R.string.linux_term_setup), v -> beginSetup());
        }
    }

    /** pct: -1 nessuna barra, -2 barra indeterminata, 0..100 avanzamento */
    private void show(String key, String t, String d, int pct, String label, View.OnClickListener l) {
        if (web != null) { web.setVisibility(View.GONE); }
        title.setText(t);
        desc.setText(d);
        bar.setVisibility(pct == -1 ? View.GONE : View.VISIBLE);
        bar.setIndeterminate(pct == -2);
        if (pct >= 0) bar.setProgress(pct);
        action.setVisibility(label == null ? View.GONE : View.VISIBLE);
        if (label != null) { action.setText(label); action.setOnClickListener(l); }
        shown = key;
    }

    // ---------------------------------------------------------------- installazione
    /** Un solo download per tutta l'app: setup, Bentornato e Terminale possono aprire più istanze di questa attività. */
    private static final java.util.concurrent.atomic.AtomicBoolean DOWNLOADING = new java.util.concurrent.atomic.AtomicBoolean();

    private void beginSetup() {
        if (downloadState != null) return;
        if (!startInBackground(this, getIntent().getBooleanExtra("store", false))) return;   // already running elsewhere
        downloadState = getString(R.string.linux_term_checking);
        downloadPct = -2;
        update();
    }

    /**
     * Download (signed archive from the update server) and install of Debian in the background, with the progress
     * notification: from the Terminal, or from the setup as soon as its last page (with the trailer) appears.
     * Returns false if a download is already running.
     */
    static boolean startInBackground(android.content.Context ctx, boolean store) {
        if (!DOWNLOADING.compareAndSet(false, true)) return false;
        android.content.Context c = ctx.getApplicationContext();
        LinuxProgress.downloadPct = 0;
        LinuxProgress.watch(c);
        new Thread(() -> {
            try {
                download(c);
                // app store (GNOME Software with PackageKit and Flathub) chosen in the setup or welcome back: gbos-linux
                // installs it after the configuration
                if (store) LinuxApps.request(c, "linux_extra", "gnome-software gnome-software-plugin-flatpak flatpak bubblewrap packagekit polkitd");
                LinuxApps.request(c, "linux_cmd", "install");
                // the service writes "installing" within a few seconds; meanwhile the state already shows it
                writeOta(c, "linux_status", "installing");
            } catch (Exception e) {
                writeOta(c, "linux_status", "error:download " + e.getMessage());
            } finally {
                LinuxProgress.downloadPct = -1;
                DOWNLOADING.set(false);
            }
        }, "linux-download").start();
        return true;
    }

    private static void writeOta(android.content.Context c, String name, String value) {
        File d = new File(c.getExternalFilesDir(null), "ota");
        d.mkdirs();
        try (FileOutputStream o = new FileOutputStream(new File(d, name))) { o.write(value.getBytes("UTF-8")); }
        catch (Exception ignored) { }
    }

    private static void download(android.content.Context ctx) throws Exception {
        Properties conf = new Properties();
        try (InputStream in = ctx.getAssets().open("update.conf")) { conf.load(in); }
        String base = conf.getProperty("url"), user = conf.getProperty("user"), pass = conf.getProperty("pass");
        if (base == null || user == null || pass == null || !base.startsWith("https://"))
            throw new Exception("server not configured");
        String auth = "Basic " + Base64.encodeToString((user + ":" + pass).getBytes("UTF-8"), Base64.NO_WRAP);
        byte[] json = UpdateChecker.get(base + "/linux/linux.json", auth);
        byte[] sig = UpdateChecker.get(base + "/linux/linux.json.sig", auth);
        if (!UpdateChecker.verify(ctx, json, sig)) throw new Exception("bad signature");
        JSONObject o = new JSONObject(new String(json, "UTF-8"));
        String file = o.getString("file"), sha = o.getString("sha256");
        long size = o.getLong("size");
        File dir = new File(ctx.getExternalFilesDir(null), "linux");
        dir.mkdirs();
        File part = new File(dir, "debian.tar.gz.part"), done = new File(dir, "debian.tar.gz");
        MessageDigest md = MessageDigest.getInstance("SHA-256");
        HttpURLConnection c = (HttpURLConnection) new URL(base + "/" + file).openConnection();
        c.setRequestProperty("Authorization", auth);
        c.setConnectTimeout(15000); c.setReadTimeout(60000);
        if (c.getResponseCode() != 200) throw new Exception("HTTP " + c.getResponseCode());
        long got = 0;
        try (InputStream in = c.getInputStream(); FileOutputStream out = new FileOutputStream(part)) {
            byte[] buf = new byte[1 << 16]; int n;
            while ((n = in.read(buf)) > 0) {
                out.write(buf, 0, n); md.update(buf, 0, n); got += n;
                LinuxProgress.downloadPct = (int) Math.max(0, got * 100 / Math.max(1, size));
            }
        } finally { c.disconnect(); }
        StringBuilder hex = new StringBuilder();
        for (byte x : md.digest()) hex.append(String.format("%02x", x));
        if (got != size || !hex.toString().equals(sha)) { part.delete(); throw new Exception("checksum"); }
        done.delete();   // an archive from an earlier attempt: on external storage renameTo doesn't overwrite
        if (!part.renameTo(done)) throw new Exception("rename");
    }

    // ---------------------------------------------------------------- app grafiche (server X)
    /** Server X nel processo dell'app, ponte del socket in Debian (gbos-linux display), finestra di Termux:X11. */
    private void startDisplay() {
        request("linux_cmd", "display");
        new Thread(() -> {
            String err = null;
            for (int i = 0; i < 30; i++) {             // gbos-linux copia i dati xkb (prima volta: apt)
                err = X11Server.start(this);
                if (!"xkb".equals(err)) break;
                try { Thread.sleep(2000); } catch (InterruptedException ignored) { }
            }
            final String e = err;
            h.post(() -> {
                if (e != null) { android.widget.Toast.makeText(this, "Display: " + e, android.widget.Toast.LENGTH_LONG).show(); return; }
                try {
                    startActivity(new android.content.Intent().setClassName("com.termux.x11", "com.termux.x11.MainActivity")
                            .addFlags(android.content.Intent.FLAG_ACTIVITY_NEW_TASK));
                } catch (Exception ex) {
                    android.widget.Toast.makeText(this, "Termux:X11 is not installed", android.widget.Toast.LENGTH_LONG).show();
                }
            });
        }).start();
    }

    // ---------------------------------------------------------------- terminale
    private void openTerminal() {
        String token = readOta("linux_token", "");
        if (web == null) {
            web = new WebView(this);
            web.setBackgroundColor(BG);
            WebSettings s = web.getSettings();
            s.setJavaScriptEnabled(true);
            s.setDomStorageEnabled(true);
            web.setWebViewClient(new WebViewClient() {
                @Override public void onReceivedHttpAuthRequest(WebView v, HttpAuthHandler handler, String host, String realm) {
                    if (host.equals("127.0.0.1")) handler.proceed("droid", readOta("linux_token", ""));
                    else handler.cancel();
                }
                @Override public void onReceivedError(WebView v, android.webkit.WebResourceRequest r,
                                                      android.webkit.WebResourceError err) {
                    // stato "running" rimasto da prima (Debian fermato o tablet riavviato): si riavvia il terminale
                    if (r.isForMainFrame()) {
                        writeOta("linux_status", "ready");
                        startRequested = false;
                        web.setVisibility(View.GONE);
                        shown = "";
                    }
                }
                @Override public boolean shouldOverrideUrlLoading(WebView v, android.webkit.WebResourceRequest r) {
                    return !r.getUrl().toString().startsWith(TERMINAL);    // niente navigazione altrove
                }
            });
            frame.addView(web, new FrameLayout.LayoutParams(-1, -1));
            web.loadUrl(TERMINAL);
            shown = "terminal:" + token;
        } else if (!shown.equals("terminal:" + token) || web.getVisibility() != View.VISIBLE) {
            web.reload();               // servizio riavviato: credenziali nuove
            shown = "terminal:" + token;
        }
        web.setVisibility(View.VISIBLE);
        web.requestFocus();
    }

    // ---------------------------------------------------------------- vista di stato
    private View statusPanel() {
        LinearLayout col = new LinearLayout(this);
        col.setOrientation(LinearLayout.VERTICAL);
        col.setGravity(Gravity.CENTER_HORIZONTAL);
        col.setPadding(dp(40), dp(36), dp(40), dp(36));
        GradientDrawable g = new GradientDrawable();
        g.setCornerRadius(dp(28));
        g.setColor(CARD);
        col.setBackground(g);
        android.widget.ImageView icon = new android.widget.ImageView(this);
        icon.setImageResource(R.drawable.ic_terminal);
        col.addView(icon, new LinearLayout.LayoutParams(dp(72), dp(72)));
        title = text("", 28, TEXT, "google-sans", Typeface.NORMAL);
        title.setGravity(Gravity.CENTER);
        col.addView(title, margins(dp(20)));
        desc = text("", 15, TEXT2, "google-sans-text", Typeface.NORMAL);
        desc.setGravity(Gravity.CENTER);
        col.addView(desc, margins(dp(10)));
        bar = new ProgressBar(this, null, android.R.attr.progressBarStyleHorizontal);
        bar.setMax(100);
        bar.setProgressTintList(ColorStateList.valueOf(ACCENT));
        bar.setIndeterminateTintList(ColorStateList.valueOf(ACCENT));
        bar.setProgressBackgroundTintList(ColorStateList.valueOf(TRACK));
        col.addView(bar, new LinearLayout.LayoutParams(dp(360), -2));
        ((LinearLayout.LayoutParams) bar.getLayoutParams()).topMargin = dp(24);
        action = button("", true, null);
        col.addView(action, margins(dp(28)));
        FrameLayout wrap = new FrameLayout(this);
        FrameLayout.LayoutParams lp = new FrameLayout.LayoutParams(dp(560), ViewGroup.LayoutParams.WRAP_CONTENT,
                Gravity.CENTER);
        wrap.addView(col, lp);
        return wrap;
    }

    private TextView button(String label, boolean filled, View.OnClickListener l) {
        TextView t = text(label, 15, filled ? ON_ACCENT : ACCENT, "google-sans", Typeface.BOLD);
        t.setPadding(dp(28), dp(12), dp(28), dp(12));
        t.setGravity(Gravity.CENTER);
        GradientDrawable shape = new GradientDrawable();
        shape.setCornerRadius(dp(100));
        shape.setColor(filled ? ACCENT : Color.TRANSPARENT);
        if (!filled) shape.setStroke(dp(1), 0xFF8E918F);
        GradientDrawable mask = new GradientDrawable();
        mask.setCornerRadius(dp(100));
        mask.setColor(Color.WHITE);
        t.setBackground(new RippleDrawable(ColorStateList.valueOf(0x33A8C7FA), shape, mask));
        t.setClickable(true);
        t.setOnClickListener(l);
        return t;
    }

    private TextView text(String s, int sp, int color, String family, int style) {
        TextView t = new TextView(this);
        t.setText(s);
        t.setTextSize(TypedValue.COMPLEX_UNIT_SP, sp);
        t.setTextColor(color);
        t.setTypeface(Typeface.create(family, style));
        return t;
    }

    private LinearLayout.LayoutParams margins(int top) {
        LinearLayout.LayoutParams p = new LinearLayout.LayoutParams(-2, -2);
        p.topMargin = top;
        return p;
    }

    private int dp(int v) { return Math.round(v * getResources().getDisplayMetrics().density); }

    // ---------------------------------------------------------------- file condivisi con gbos-ota
    private File otaDir() {
        File d = new File(getExternalFilesDir(null), "ota");
        d.mkdirs();
        return d;
    }

    private String readOta(String name, String def) {
        try {
            String v = new String(java.nio.file.Files.readAllBytes(new File(otaDir(), name).toPath()), "UTF-8").trim();
            return v.isEmpty() ? def : v;
        } catch (Exception e) { return def; }
    }

    private void writeOta(String name, String value) {
        try (FileOutputStream o = new FileOutputStream(new File(otaDir(), name))) { o.write(value.getBytes("UTF-8")); }
        catch (Exception ignored) { }
    }

    private boolean request(String name, String value) {
        try {
            File tmp = new File(otaDir(), name + ".tmp");
            try (FileOutputStream o = new FileOutputStream(tmp)) { o.write(value.getBytes("UTF-8")); }
            return tmp.renameTo(new File(otaDir(), name));
        } catch (Exception e) { return false; }
    }
}
