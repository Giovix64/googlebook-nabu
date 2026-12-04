package com.gbos.linuxwindows;

import android.content.Context;
import android.content.Intent;
import android.graphics.Bitmap;
import android.net.LocalServerSocket;
import android.net.LocalSocket;
import android.os.Process;
import java.io.DataInputStream;
import java.io.IOException;
import java.io.OutputStream;
import java.nio.ByteBuffer;
import java.nio.ByteOrder;
import java.nio.IntBuffer;
import java.nio.charset.StandardCharsets;
import java.util.HashMap;
import java.util.Map;

/**
 * Finestre Linux come finestre Android separate: ponte con gbos-wm (Debian, server X invisibile Xvfb).
 *
 * App separata dal Device helper: il launcher di Googlebook (modalità desktop) riporta davanti una finestra già
 * aperta dello stesso pacchetto invece di aprire un'altra icona; con le finestre nel Device helper non si aprivano
 * altre app Linux né il Terminale.
 * Socket Unix astratto "gbos-linux-wm-<uid>": si accetta solo l'utente Debian (UID 5900), come il ponte audio.
 * Per ogni finestra principale di un'app Linux gbos-wm manda NEW; qui si tiene una bitmap con i pixel (FRAME: solo
 * le zone cambiate) e si apre una LinuxWindowActivity in un task suo, con nome e icona dell'app nella barra.
 * Dalla finestra Android tornano dimensione, tocchi, tasti e testo. Protocollo: vedi scripts/linux/gbos-wm/gbos-wm.c.
 */
final class LinuxWm {
    static final int NEW = 1, GONE = 2, TITLE = 3, FRAME = 4, SIZE = 5, CAPS = 6;
    static final int RESIZE = 101, MOTION = 102, BUTTON = 103, KEY = 104, TEXT = 105, CLOSE = 106, FOCUS = 107,
            SCROLL = 108, TOUCH = 109;
    /** The X server has a real touchscreen (Xorg + gbos-touchdev): fingers go as touches, not as a mouse. */
    volatile boolean touch;

    /** Stato di una finestra Linux (letto dall'attività). */
    static final class Win {
        final int id;
        volatile String title, cls;
        volatile Bitmap bmp;
        volatile LinuxWindowActivity activity;
        boolean gone;
        Win(int id) { this.id = id; }
    }

    private static LinuxWm instance;
    private final Context app;
    private final LocalServerSocket server;
    private final Map<Integer, Win> wins = new HashMap<>();
    private OutputStream out;

    static synchronized void start(Context c) throws IOException {
        if (instance == null) instance = new LinuxWm(c.getApplicationContext());
    }

    static LinuxWm get() { return instance; }

    /** gbos-wm collegato (modalità finestre separate attiva in Debian). */
    static boolean connected() {
        LinuxWm w = instance;
        if (w == null) return false;
        synchronized (w) { return w.out != null; }
    }

    private LinuxWm(Context c) throws IOException {
        app = c;
        server = new LocalServerSocket("gbos-linux-wm-" + Process.myUid());
        Thread t = new Thread(this::acceptLoop, "gbos-linux-wm");
        t.setDaemon(true);
        t.start();
    }

    Win win(int id) { synchronized (wins) { return wins.get(id); } }

    private void acceptLoop() {
        while (true) {
            try (LocalSocket s = server.accept()) {
                if (s.getPeerCredentials().getUid() != 5900) continue;
                synchronized (this) { out = s.getOutputStream(); }
                read(new DataInputStream(s.getInputStream()));
            } catch (IOException e) {
                android.util.Log.w("gbos-linux-wm", "connessione chiusa", e);
            } finally {
                synchronized (this) { out = null; }
                // gbos-wm ripartito: le finestre verranno annunciate di nuovo
                synchronized (wins) {
                    for (Win w : wins.values()) gone(w);
                    wins.clear();
                }
            }
        }
    }

    private static int le(DataInputStream in) throws IOException { return Integer.reverseBytes(in.readInt()); }

    private void read(DataInputStream in) throws IOException {
        byte[] buf = new byte[0];
        while (true) {
            int type = le(in), len = le(in);
            if (len < 0 || len > 64 << 20) throw new IOException("messaggio troppo grande");
            if (buf.length < len) buf = new byte[len];
            in.readFully(buf, 0, len);
            ByteBuffer b = ByteBuffer.wrap(buf, 0, len).order(ByteOrder.LITTLE_ENDIAN);
            switch (type) {
                case CAPS: touch = (b.getInt() & 1) != 0; break;
                case NEW: {
                    int id = b.getInt(), w = b.getInt(), h = b.getInt();
                    String[] s = strings(buf, 12, len);
                    Win v;
                    synchronized (wins) {
                        v = wins.get(id);
                        if (v == null) wins.put(id, v = new Win(id));
                    }
                    v.title = s[0];
                    v.cls = s.length > 1 ? s[1] : "";
                    v.bmp = Bitmap.createBitmap(Math.max(1, w), Math.max(1, h), Bitmap.Config.ARGB_8888);
                    if (v.activity == null) open(v);
                    break;
                }
                case SIZE: {
                    Win v = win(b.getInt());
                    int w = b.getInt(), h = b.getInt();
                    if (v != null && v.bmp != null && (v.bmp.getWidth() != w || v.bmp.getHeight() != h)) {
                        Bitmap nb = Bitmap.createBitmap(Math.max(1, w), Math.max(1, h), Bitmap.Config.ARGB_8888);
                        new android.graphics.Canvas(nb).drawBitmap(v.bmp, 0, 0, null);
                        v.bmp = nb;
                    }
                    break;
                }
                case FRAME: {
                    Win v = win(b.getInt());
                    int x = b.getInt(), y = b.getInt(), w = b.getInt(), h = b.getInt();
                    Bitmap bm = v == null ? null : v.bmp;
                    if (bm == null || x < 0 || y < 0 || w <= 0 || h <= 0 || x + w > bm.getWidth() || y + h > bm.getHeight()
                            || (long) w * h * 4 != len - 20) break;
                    IntBuffer ib = b.asIntBuffer();
                    int[] px = new int[w * h];
                    ib.get(px);
                    bm.setPixels(px, 0, w, x, y, w, h);
                    LinuxWindowActivity a = v.activity;
                    if (a != null) a.damaged(x, y, w, h);
                    break;
                }
                case TITLE: {
                    Win v = win(b.getInt());
                    if (v != null) {
                        v.title = strings(buf, 4, len)[0];
                        LinuxWindowActivity a = v.activity;
                        if (a != null) a.titleChanged();
                    }
                    break;
                }
                case GONE: {
                    Win v;
                    synchronized (wins) { v = wins.remove(b.getInt()); }
                    if (v != null) gone(v);
                    break;
                }
                default: break;
            }
        }
    }

    private static String[] strings(byte[] buf, int off, int len) {
        return new String(buf, off, Math.max(0, len - off), StandardCharsets.UTF_8).split("\0", -1);
    }

    private void open(Win v) {
        // posto LinuxWinNN dell'app (nome e icona dell'app nella barra del titolo e delle applicazioni). La finestra
        // la apre il Device helper (WmService.client): può avviare attività dal servizio; questa app no.
        int slot = Catalog.slotFor(app, v.cls, v.title);
        if (!WmService.openWindow(v.id, slot)) {
            Intent i = new Intent().setClassName(app, slot > 0
                    ? String.format(java.util.Locale.ROOT, "com.gbos.linuxwindows.LinuxWin%02d", slot)
                    : "com.gbos.linuxwindows.LinuxWindowActivity").putExtra("id", v.id)
                    .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK | Intent.FLAG_ACTIVITY_NEW_DOCUMENT | Intent.FLAG_ACTIVITY_MULTIPLE_TASK);
            try { app.startActivity(i); } catch (Exception e) { android.util.Log.w("gbos-linux-wm", "finestra", e); }
        }
    }

    private static void gone(Win v) {
        v.gone = true;
        LinuxWindowActivity a = v.activity;
        if (a != null) a.runOnUiThread(a::finishAndRemoveTask);
    }

    // ---------------------------------------------------------------- verso gbos-wm
    synchronized void send(int type, int... v) { send(type, v, null); }

    synchronized void send(int type, int[] v, byte[] extra) {
        if (out == null) return;
        int n = v.length * 4 + (extra == null ? 0 : extra.length);
        ByteBuffer b = ByteBuffer.allocate(8 + n).order(ByteOrder.LITTLE_ENDIAN);
        b.putInt(type).putInt(n);
        for (int x : v) b.putInt(x);
        if (extra != null) b.put(extra);
        try { out.write(b.array()); out.flush(); } catch (IOException e) { out = null; }
    }

    void text(String s) { send(TEXT, new int[0], s.getBytes(StandardCharsets.UTF_8)); }
}
