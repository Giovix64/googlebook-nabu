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
    private LinearLayout termRoot;                   // schede + terminale + tasti (visibile quando Linux è avviato)
    private final java.util.ArrayList<Tab> tabs = new java.util.ArrayList<>();
    private Tab cur;
    private LinearLayout tabStrip, keyRow;
    private FrameLayout webHolder;
    private TextView ctrlKey, selectKey, flash;
    private boolean ctrlOn, selectOn;
    private String token = "";
    private TextView title, desc;
    private ProgressBar bar;
    private TextView action, fromFile;
    private static final int REQ_FILE = 41;
    /** true while the archive comes from a file chosen by the user (offline install), not from the server */
    static volatile boolean importing;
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
        if (termRoot != null && termRoot.getVisibility() == View.VISIBLE) moveTaskToBack(true);   // il terminale resta aperto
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
            show("download", getString(importing ? R.string.linux_term_copying : R.string.linux_term_downloading),
                    LinuxProgress.downloadPct + "%",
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
            fromFile.setVisibility(View.VISIBLE);
        } else {
            show("none", getString(R.string.linux_title), getString(R.string.linux_term_setup_desc), -1,
                    getString(R.string.linux_term_setup), v -> beginSetup());
            fromFile.setVisibility(View.VISIBLE);
        }
    }

    /** pct: -1 nessuna barra, -2 barra indeterminata, 0..100 avanzamento */
    private void show(String key, String t, String d, int pct, String label, View.OnClickListener l) {
        if (termRoot != null) { termRoot.setVisibility(View.GONE); }
        title.setText(t);
        desc.setText(d);
        bar.setVisibility(pct == -1 ? View.GONE : View.VISIBLE);
        bar.setIndeterminate(pct == -2);
        if (pct >= 0) bar.setProgress(pct);
        action.setVisibility(label == null ? View.GONE : View.VISIBLE);
        if (label != null) { action.setText(label); action.setOnClickListener(l); }
        fromFile.setVisibility(View.GONE);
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
        importing = false;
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
        // resumes after a dropped connection (Range) instead of starting again: with a weak Wi-Fi a single drop
        // used to cancel the whole download at 10-40%. Gives up after 8 attempts in a row without any progress.
        if (part.length() > size) part.delete();
        int fails = 0;
        while (part.length() < size) {
            long have = part.length(), before = have;
            HttpURLConnection c = null;
            try {
                c = (HttpURLConnection) new URL(base + "/" + file).openConnection();
                c.setRequestProperty("Authorization", auth);
                if (have > 0) c.setRequestProperty("Range", "bytes=" + have + "-");
                c.setConnectTimeout(15000); c.setReadTimeout(30000);
                int code = c.getResponseCode();
                if (code == 200) have = 0;                       // the server ignored Range: from the start
                else if (code != 206) throw new Exception("HTTP " + code);
                try (InputStream in = c.getInputStream(); FileOutputStream out = new FileOutputStream(part, have > 0)) {
                    byte[] buf = new byte[1 << 16]; int n;
                    while ((n = in.read(buf)) > 0) {
                        out.write(buf, 0, n); have += n;
                        LinuxProgress.downloadPct = (int) Math.max(0, have * 100 / Math.max(1, size));
                    }
                }
            } catch (java.io.IOException e) {
                if (part.length() > before) fails = 0;
                if (++fails >= 8) throw e;
                try { Thread.sleep(Math.min(30000, 2000L * fails)); } catch (InterruptedException ignored) { }
            } finally { if (c != null) c.disconnect(); }
        }
        if (part.length() != size || !sha256(part).equals(sha)) { part.delete(); throw new Exception("checksum"); }
        done.delete();   // an archive from an earlier attempt: on external storage renameTo doesn't overwrite
        if (!part.renameTo(done)) throw new Exception("rename");
    }

    private static String sha256(File f) throws Exception {
        MessageDigest md = MessageDigest.getInstance("SHA-256");
        try (InputStream in = new java.io.FileInputStream(f)) {
            byte[] buf = new byte[1 << 16]; int n;
            while ((n = in.read(buf)) > 0) md.update(buf, 0, n);
        }
        StringBuilder hex = new StringBuilder();
        for (byte x : md.digest()) hex.append(String.format("%02x", x));
        return hex.toString();
    }

    // ---------------------------------------------------------------- installazione da file (senza rete)
    private void pickFile() {
        android.content.Intent i = new android.content.Intent(android.content.Intent.ACTION_OPEN_DOCUMENT)
                .addCategory(android.content.Intent.CATEGORY_OPENABLE).setType("*/*");
        try { startActivityForResult(i, REQ_FILE); }
        catch (Exception e) { android.widget.Toast.makeText(this, e.toString(), android.widget.Toast.LENGTH_LONG).show(); }
    }

    @Override
    protected void onActivityResult(int req, int res, android.content.Intent data) {
        super.onActivityResult(req, res, data);
        if (req != REQ_FILE || res != RESULT_OK || data == null || data.getData() == null) return;
        if (downloadState != null || !importInBackground(this, data.getData())) return;
        downloadState = getString(R.string.linux_term_checking_file);
        downloadPct = -2;
        update();
    }

    /**
     * Offline install: the Linux file is a tar with linux.json + linux.json.sig (signed with the update key, like the
     * online download) followed by debian.tar.gz, which is copied to files/linux and checked (size and SHA-256).
     */
    static boolean importInBackground(android.content.Context ctx, android.net.Uri uri) {
        if (!DOWNLOADING.compareAndSet(false, true)) return false;
        importing = true;
        android.content.Context c = ctx.getApplicationContext();
        LinuxProgress.downloadPct = 0;
        LinuxProgress.watch(c);
        new Thread(() -> {
            try {
                importFile(c, uri);
                LinuxApps.request(c, "linux_cmd", "install");
                writeOta(c, "linux_status", "installing");
            } catch (Exception e) {
                writeOta(c, "linux_status", "error:file " + e.getMessage());
            } finally {
                LinuxProgress.downloadPct = -1;
                DOWNLOADING.set(false);
            }
        }, "linux-import").start();
        return true;
    }

    private static void importFile(android.content.Context ctx, android.net.Uri uri) throws Exception {
        File dir = new File(ctx.getExternalFilesDir(null), "linux");
        dir.mkdirs();
        File part = new File(dir, "debian.tar.gz.part"), done = new File(dir, "debian.tar.gz");
        byte[] json = null, sig = null, h = new byte[512];
        try (InputStream in = new java.io.BufferedInputStream(ctx.getContentResolver().openInputStream(uri), 1 << 16)) {
            while (true) {
                if (!readFully(in, h, h.length)) break;
                boolean zero = true;
                for (byte x : h) if (x != 0) { zero = false; break; }
                if (zero) break;
                String name = new String(h, 0, 100, "UTF-8");
                int z = name.indexOf(0); if (z >= 0) name = name.substring(0, z);
                if (name.startsWith("./")) name = name.substring(2);
                long size = Long.parseLong(new String(h, 124, 12, "US-ASCII").replace("\0", "").trim(), 8);
                long pad = (512 - size % 512) % 512;
                if (name.equals("linux.json") || name.equals("linux.json.sig")) {
                    if (size > 65536) throw new Exception("not a Linux file");
                    byte[] b = new byte[(int) size];
                    if (!readFully(in, b, b.length)) throw new Exception("truncated");
                    if (name.equals("linux.json")) json = b; else sig = b;
                    skip(in, pad);
                } else if (name.equals("debian.tar.gz")) {
                    if (json == null || sig == null || !UpdateChecker.verify(ctx, json, sig)) throw new Exception("bad signature");
                    JSONObject o = new JSONObject(new String(json, "UTF-8"));
                    if (o.getLong("size") != size) throw new Exception("size");
                    long got = 0;
                    try (FileOutputStream out = new FileOutputStream(part)) {
                        byte[] buf = new byte[1 << 16];
                        while (got < size) {
                            int n = in.read(buf, 0, (int) Math.min(buf.length, size - got));
                            if (n <= 0) throw new Exception("truncated");
                            out.write(buf, 0, n); got += n;
                            LinuxProgress.downloadPct = (int) (got * 100 / Math.max(1, size));
                        }
                    }
                    if (!sha256(part).equals(o.getString("sha256"))) { part.delete(); throw new Exception("checksum"); }
                    done.delete();
                    if (!part.renameTo(done)) throw new Exception("rename");
                    return;
                } else {
                    skip(in, size + pad);
                }
            }
        }
        throw new Exception("not a Linux file");
    }

    private static boolean readFully(InputStream in, byte[] b, int len) throws java.io.IOException {
        int off = 0;
        while (off < len) { int n = in.read(b, off, len - off); if (n <= 0) return false; off += n; }
        return true;
    }

    private static void skip(InputStream in, long n) throws java.io.IOException {
        while (n > 0) { long k = in.skip(n); if (k <= 0) { if (in.read() < 0) return; k = 1; } n -= k; }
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
    // Schede: ogni scheda è una WebView su ttyd, che per ogni connessione apre una shell nuova (chiudere la scheda
    // chiude la sua shell). Sopra le schede, sotto la barra dei tasti (Esc, Tab, Ctrl, frecce, Seleziona, Copia,
    // Incolla) per la tastiera su schermo. Il JS (window.gbos) parla con xterm.js di ttyd (window.term).
    private static final int MAX_TABS = 8;

    private static final class Tab {
        WebView web;
        LinearLayout chip;
        TextView label, close;
        String title = "";
        int number;
    }

    /** Ponte JS -> app (solo per la pagina di ttyd su 127.0.0.1). */
    private final class Bridge {
        @android.webkit.JavascriptInterface public void copy(String s) { h.post(() -> copyText(s)); }
        @android.webkit.JavascriptInterface public void ctrlUsed() { h.post(() -> setCtrl(false)); }
        @android.webkit.JavascriptInterface public void shortcut(String k) {
            h.post(() -> {
                switch (k) {
                    case "new": addTab(); break;
                    case "close": if (cur != null) closeTab(cur); break;
                    case "next": cycleTab(1); break;
                    case "prev": cycleTab(-1); break;
                    case "paste": pasteText(); break;
                    default: break;
                }
            });
        }
    }

    private static final String JS =
        "(function(){if(window.gbos)return;var ctrl=false,sel=false;"
      + "function T(){return window.term;}"
      + "function send(d){var t=T();if(!t)return;if(t.input)t.input(d,true);else t._core.coreService.triggerDataEvent(d,true);}"
      + "function cc(c){if(c>=97&&c<=122)c-=32;if(c>=64&&c<=95)return c-64;if(c===32)return 0;if(c===63)return 127;return -1;}"
      // Ctrl armato: il prossimo carattere (tastiera su schermo o fisica) diventa un carattere di controllo
      + "var os=WebSocket.prototype.send;WebSocket.prototype.send=function(m){try{if(ctrl){var u=null;"
      + "if(m instanceof ArrayBuffer)u=new Uint8Array(m);else if(ArrayBuffer.isView(m))u=new Uint8Array(m.buffer,m.byteOffset,m.byteLength);"
      + "if(u&&u.length===2&&u[0]===48){var k=cc(u[1]);if(k>=0){ctrl=false;GbosTerm.ctrlUsed();return os.call(this,new Uint8Array([48,k]));}}"
      + "else if(typeof m==='string'&&m.length===2&&m[0]==='0'){var k2=cc(m.charCodeAt(1));if(k2>=0){ctrl=false;GbosTerm.ctrlUsed();return os.call(this,'0'+String.fromCharCode(k2));}}}}catch(e){}"
      + "return os.call(this,m);};"
      // selezione col dito: tocchi -> eventi del mouse per la selezione di xterm
      + "function mm(){var t=T();return !!(t&&t.modes&&t.modes.mouseTrackingMode&&t.modes.mouseTrackingMode!=='none');}"
      + "function fire(type,p,tg){tg.dispatchEvent(new MouseEvent(type,{bubbles:true,cancelable:true,view:window,clientX:p.clientX,clientY:p.clientY,"
      + "screenX:p.screenX,screenY:p.screenY,button:0,buttons:type==='mouseup'?0:1,shiftKey:mm(),detail:1}));}"
      + "function scr(){return document.querySelector('.xterm-screen');}"
      + "document.addEventListener('touchstart',function(e){if(!sel||!scr())return;e.preventDefault();e.stopImmediatePropagation();fire('mousedown',e.touches[0],scr());},{capture:true,passive:false});"
      + "document.addEventListener('touchmove',function(e){if(!sel)return;e.preventDefault();e.stopImmediatePropagation();fire('mousemove',e.touches[0],document);},{capture:true,passive:false});"
      + "document.addEventListener('touchend',function(e){if(!sel)return;e.preventDefault();e.stopImmediatePropagation();fire('mouseup',e.changedTouches[0],document);},{capture:true,passive:false});"
      // scorciatoie della tastiera fisica, come nei terminali Linux (nella pagina: i tasti arrivano alla WebView
      // attraverso la tastiera di sistema, non passano da Activity.dispatchKeyEvent)
      + "document.addEventListener('keydown',function(e){if(!e.ctrlKey||e.altKey||e.metaKey)return;var k=null,c=e.code;"
      + "if(c==='Tab')k=e.shiftKey?'prev':'next';else if(e.shiftKey&&c==='KeyT')k='new';else if(e.shiftKey&&c==='KeyW')k='close';"
      + "else if(e.shiftKey&&c==='KeyV')k='paste';else if(e.shiftKey&&c==='KeyC'){e.preventDefault();e.stopImmediatePropagation();window.gbos.copy();return;}"
      + "if(k){e.preventDefault();e.stopImmediatePropagation();GbosTerm.shortcut(k);}},true);"
      + "window.gbos={send:send,ctrl:function(on){ctrl=on;},select:function(on){sel=on;},"
      + "copy:function(){var t=T();var s=t?t.getSelection():'';GbosTerm.copy(s||'');if(s)t.clearSelection();},"
      + "paste:function(s){var t=T();if(t){t.paste(s);t.focus();}},focus:function(){var t=T();if(t)t.focus();}};"
      + "})();";

    private void openTerminal() {
        String tk = readOta("linux_token", "");
        if (termRoot == null) {
            buildTerminal();
            token = tk;
            addTab();
            shown = "terminal";
        } else if (!tk.equals(token) || termRoot.getVisibility() != View.VISIBLE) {
            token = tk;                 // servizio riavviato: credenziali nuove (e shell nuove) per tutte le schede
            for (Tab t : tabs) t.web.reload();
            shown = "terminal";
        }
        termRoot.setVisibility(View.VISIBLE);
        if (cur != null && !selectOn) cur.web.requestFocus();
    }

    private void buildTerminal() {
        termRoot = new LinearLayout(this);
        termRoot.setOrientation(LinearLayout.VERTICAL);
        termRoot.setBackgroundColor(BG);

        // barra delle schede
        LinearLayout top = new LinearLayout(this);
        top.setOrientation(LinearLayout.HORIZONTAL);
        top.setGravity(Gravity.CENTER_VERTICAL);
        top.setPadding(dp(8), dp(6), dp(8), dp(6));
        android.widget.HorizontalScrollView sc = new android.widget.HorizontalScrollView(this);
        sc.setHorizontalScrollBarEnabled(false);
        tabStrip = new LinearLayout(this);
        tabStrip.setOrientation(LinearLayout.HORIZONTAL);
        tabStrip.setGravity(Gravity.CENTER_VERTICAL);
        sc.addView(tabStrip);
        top.addView(sc, new LinearLayout.LayoutParams(0, -2, 1));
        TextView add = iconKey("+", 22);
        add.setContentDescription(getString(R.string.linux_term_new_tab));
        add.setOnClickListener(v -> addTab());
        top.addView(add, new LinearLayout.LayoutParams(dp(40), dp(36)));
        termRoot.addView(top, new LinearLayout.LayoutParams(-1, -2));

        webHolder = new FrameLayout(this);
        webHolder.setBackgroundColor(CARD);
        termRoot.addView(webHolder, new LinearLayout.LayoutParams(-1, 0, 1));

        // barra dei tasti (non prende il focus: la tastiera su schermo resta aperta)
        android.widget.HorizontalScrollView ks = new android.widget.HorizontalScrollView(this);
        ks.setHorizontalScrollBarEnabled(false);
        ks.setFocusable(false);
        keyRow = new LinearLayout(this);
        keyRow.setOrientation(LinearLayout.HORIZONTAL);
        keyRow.setGravity(Gravity.CENTER_VERTICAL);
        keyRow.setPadding(dp(8), dp(6), dp(8), dp(6));
        ks.addView(keyRow);
        key("Esc", "\u001b");
        key("Tab", "\t");
        ctrlKey = key("Ctrl", null);
        ctrlKey.setOnClickListener(v -> setCtrl(!ctrlOn));
        gap();
        key("^C", "\u0003");
        key("^D", "\u0004");
        key("^L", "\u000c");
        key("^Z", "\u001a");
        gap();
        key("←", "\u001b[D");
        key("↑", "\u001b[A");
        key("↓", "\u001b[B");
        key("→", "\u001b[C");
        key("Home", "\u001b[H");
        key("End", "\u001b[F");
        gap();
        selectKey = key(getString(R.string.linux_term_select), null);
        selectKey.setOnClickListener(v -> setSelect(!selectOn));
        key(getString(R.string.linux_term_copy), null).setOnClickListener(v -> js("gbos.copy()"));
        key(getString(R.string.linux_term_paste), null).setOnClickListener(v -> pasteText());
        termRoot.addView(ks, new LinearLayout.LayoutParams(-1, -2));

        frame.addView(termRoot, new FrameLayout.LayoutParams(-1, -1));

        // avviso ("Copiato") in una pillola che svanisce
        flash = text("", 14, ON_ACCENT, "google-sans", Typeface.BOLD);
        flash.setPadding(dp(18), dp(10), dp(18), dp(10));
        GradientDrawable fb = new GradientDrawable();
        fb.setCornerRadius(dp(100));
        fb.setColor(ACCENT);
        flash.setBackground(fb);
        flash.setAlpha(0f);
        flash.setVisibility(View.GONE);
        FrameLayout.LayoutParams flp = new FrameLayout.LayoutParams(-2, -2, Gravity.BOTTOM | Gravity.CENTER_HORIZONTAL);
        flp.bottomMargin = dp(72);
        frame.addView(flash, flp);
    }

    @android.annotation.SuppressLint({"SetJavaScriptEnabled", "AddJavascriptInterface"})
    private void addTab() {
        if (tabs.size() >= MAX_TABS) { notice(getString(R.string.linux_term_max_tabs)); return; }
        Tab t = new Tab();
        int n = 1;
        for (boolean used = true; used; ) {         // numero libero più basso: "Terminal 1", "Terminal 2"...
            used = false;
            for (Tab o : tabs) if (o.number == n) { used = true; n++; break; }
        }
        t.number = n;
        WebView w = new WebView(this);
        t.web = w;
        w.setBackgroundColor(CARD);
        WebSettings s = w.getSettings();
        s.setJavaScriptEnabled(true);
        s.setDomStorageEnabled(true);
        w.addJavascriptInterface(new Bridge(), "GbosTerm");
        w.setWebViewClient(new WebViewClient() {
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
                    termRoot.setVisibility(View.GONE);
                    shown = "";
                }
            }
            @Override public boolean shouldOverrideUrlLoading(WebView v, android.webkit.WebResourceRequest r) {
                return !r.getUrl().toString().startsWith(TERMINAL);    // niente navigazione altrove
            }
            @Override public void onPageFinished(WebView v, String url) {
                if (!url.startsWith(TERMINAL)) return;
                v.evaluateJavascript(JS, null);
                if (t == cur) {
                    v.evaluateJavascript("gbos.ctrl(" + ctrlOn + ");gbos.select(" + selectOn + ")", null);
                }
            }
        });
        w.setWebChromeClient(new android.webkit.WebChromeClient() {
            @Override public void onReceivedTitle(WebView v, String title) {
                // ttyd: "<titolo del terminale> | <comando>": resta solo il titolo (es. "droid@localhost: ~")
                String x = title == null ? "" : title;
                int bar = x.lastIndexOf(" | ");
                if (bar > 0) x = x.substring(0, bar);
                t.title = x.startsWith("ttyd") || x.startsWith("http") ? "" : x.trim();
                refreshChip(t);
            }
        });
        t.chip = new LinearLayout(this);
        t.chip.setOrientation(LinearLayout.HORIZONTAL);
        t.chip.setGravity(Gravity.CENTER_VERTICAL);
        t.chip.setPadding(dp(14), 0, dp(6), 0);
        t.label = text("", 14, TEXT2, "google-sans", Typeface.NORMAL);
        t.label.setSingleLine(true);
        t.label.setEllipsize(android.text.TextUtils.TruncateAt.END);
        t.label.setMaxWidth(dp(200));
        t.chip.addView(t.label);
        t.close = text("✕", 13, TEXT2, "google-sans", Typeface.NORMAL);
        t.close.setGravity(Gravity.CENTER);
        t.close.setContentDescription(getString(R.string.linux_term_close_tab));
        t.close.setOnClickListener(v -> closeTab(t));
        t.close.setBackground(ripple(Color.TRANSPARENT, 100));
        t.chip.addView(t.close, new LinearLayout.LayoutParams(dp(28), dp(28)));
        t.chip.setOnClickListener(v -> selectTab(t));
        LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(-2, dp(36));
        lp.rightMargin = dp(6);
        tabStrip.addView(t.chip, lp);
        tabs.add(t);
        webHolder.addView(w, new FrameLayout.LayoutParams(-1, -1));
        w.loadUrl(TERMINAL);
        selectTab(t);
    }

    private void selectTab(Tab t) {
        if (cur != null && cur != t) cur.web.evaluateJavascript("window.gbos&&(gbos.ctrl(false),gbos.select(false))", null);
        cur = t;
        ctrlOn = false;
        selectOn = false;
        for (Tab o : tabs) {
            o.web.setVisibility(o == t ? View.VISIBLE : View.INVISIBLE);
            refreshChip(o);
        }
        styleToggle(ctrlKey, false);
        styleToggle(selectKey, false);
        t.web.requestFocus();
        js("gbos.focus()");
        final View chip = t.chip;
        chip.post(() -> chip.requestRectangleOnScreen(new android.graphics.Rect(0, 0, chip.getWidth(), chip.getHeight())));
    }

    private void closeTab(Tab t) {
        if (tabs.size() <= 1) return;
        int i = tabs.indexOf(t);
        tabs.remove(t);
        tabStrip.removeView(t.chip);
        webHolder.removeView(t.web);
        t.web.destroy();                // si chiude la connessione: ttyd termina la shell di questa scheda
        if (cur == t) selectTab(tabs.get(Math.min(i, tabs.size() - 1)));
        else for (Tab o : tabs) refreshChip(o);
    }

    private void cycleTab(int dir) {
        if (tabs.size() < 2 || cur == null) return;
        int i = (tabs.indexOf(cur) + dir + tabs.size()) % tabs.size();
        selectTab(tabs.get(i));
    }

    private void refreshChip(Tab t) {
        boolean on = t == cur;
        t.label.setText(t.title.isEmpty() ? getString(R.string.linux_term_tab, t.number) : t.number + "  \u00b7  " + t.title);
        t.label.setTextColor(on ? ON_ACCENT : TEXT2);
        t.label.setTypeface(Typeface.create("google-sans", on ? Typeface.BOLD : Typeface.NORMAL));
        t.close.setTextColor(on ? ON_ACCENT : TEXT2);
        t.close.setVisibility(tabs.size() > 1 ? View.VISIBLE : View.GONE);
        t.chip.setPadding(dp(14), 0, tabs.size() > 1 ? dp(6) : dp(14), 0);
        t.chip.setBackground(ripple(on ? ACCENT : CARD, 100));
    }

    private void setCtrl(boolean on) {
        ctrlOn = on;
        styleToggle(ctrlKey, on);
        js("gbos.ctrl(" + on + ")");
    }

    private void setSelect(boolean on) {
        selectOn = on;
        styleToggle(selectKey, on);
        js("gbos.select(" + on + ")");
        if (on) notice(getString(R.string.linux_term_select_hint));
    }

    private void js(String code) {
        if (cur != null) cur.web.evaluateJavascript("window.gbos&&" + code, null);
    }

    private void sendKeys(String seq) {
        js("gbos.send(" + JSONObject.quote(seq) + ")");
        if (ctrlOn) setCtrl(false);
    }

    private void copyText(String s) {
        if (s == null || s.isEmpty()) { notice(getString(R.string.linux_term_nothing_selected)); return; }
        android.content.ClipboardManager cm = getSystemService(android.content.ClipboardManager.class);
        cm.setPrimaryClip(android.content.ClipData.newPlainText("Terminal", s));
        if (selectOn) setSelect(false);
        notice(getString(R.string.linux_term_copied));
    }

    private void pasteText() {
        android.content.ClipboardManager cm = getSystemService(android.content.ClipboardManager.class);
        android.content.ClipData c = cm.getPrimaryClip();
        if (c == null || c.getItemCount() == 0) return;
        CharSequence t = c.getItemAt(0).coerceToText(this);
        if (t == null || t.length() == 0) return;
        js("gbos.paste(" + JSONObject.quote(t.toString()) + ")");
    }

    private void notice(String s) {
        flash.animate().cancel();
        flash.setText(s);
        flash.setVisibility(View.VISIBLE);
        flash.animate().alpha(1f).setDuration(150).withEndAction(() ->
                flash.animate().alpha(0f).setStartDelay(1400).setDuration(300)
                        .withEndAction(() -> flash.setVisibility(View.GONE))).start();
    }

    /** Tasto della barra: seq != null manda quella sequenza al terminale. */
    private TextView key(String label, String seq) {
        TextView k = text(label, 14, TEXT, "google-sans", Typeface.NORMAL);
        k.setGravity(Gravity.CENTER);
        k.setMinWidth(dp(48));
        k.setPadding(dp(12), 0, dp(12), 0);
        k.setFocusable(false);
        k.setBackground(ripple(CARD, 10));
        if (seq != null) k.setOnClickListener(v -> sendKeys(seq));
        LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(-2, dp(40));
        lp.rightMargin = dp(6);
        keyRow.addView(k, lp);
        return k;
    }

    private void gap() {
        View v = new View(this);
        keyRow.addView(v, new LinearLayout.LayoutParams(dp(10), 1));
    }

    private TextView iconKey(String label, int sp) {
        TextView k = text(label, sp, TEXT, "google-sans", Typeface.NORMAL);
        k.setGravity(Gravity.CENTER);
        k.setFocusable(false);
        k.setBackground(ripple(CARD, 100));
        return k;
    }

    private void styleToggle(TextView k, boolean on) {
        if (k == null) return;
        k.setTextColor(on ? ON_ACCENT : TEXT);
        k.setTypeface(Typeface.create("google-sans", on ? Typeface.BOLD : Typeface.NORMAL));
        k.setBackground(ripple(on ? ACCENT : CARD, 10));
    }

    private android.graphics.drawable.Drawable ripple(int color, int radiusDp) {
        GradientDrawable shape = new GradientDrawable();
        shape.setCornerRadius(dp(radiusDp));
        shape.setColor(color);
        GradientDrawable mask = new GradientDrawable();
        mask.setCornerRadius(dp(radiusDp));
        mask.setColor(Color.WHITE);
        return new RippleDrawable(ColorStateList.valueOf(0x33A8C7FA), shape, mask);
    }

    @Override
    protected void onDestroy() {
        for (Tab t : tabs) t.web.destroy();
        tabs.clear();
        super.onDestroy();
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
        // offline install: the complete Linux file (googlebook-linux-offline-*.tar) copied to the tablet
        fromFile = button(getString(R.string.linux_term_from_file), false, v -> pickFile());
        col.addView(fromFile, margins(dp(12)));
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
