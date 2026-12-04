package com.gbos.penstatus;

import android.content.ComponentName;
import android.content.Context;
import android.content.Intent;
import android.content.ServiceConnection;
import android.os.Bundle;
import android.os.Handler;
import android.os.IBinder;
import android.os.Looper;
import android.os.Message;
import android.os.Messenger;
import android.os.RemoteException;
import java.util.List;

/**
 * Collegamento con l'app delle finestre Linux (com.gbos.linuxwindows, apps/linuxwin): la tiene attiva (servizio
 * collegato), le passa il catalogo delle app Linux (nome e posto LinuxWinNN) e apre le finestre che chiede: questa
 * app può avviare attività dal servizio (START_ACTIVITIES_FROM_BACKGROUND), quella no.
 * Le finestre stanno in un'altra app perché il launcher di Googlebook, in modalità desktop, riporta davanti una
 * finestra già aperta dello stesso pacchetto invece di aprire un'altra sua icona (app Linux, Terminale).
 */
final class LinuxWinLink {
    static final String PKG = "com.gbos.linuxwindows";
    private static final int MSG_CATALOG = 1, MSG_HELLO = 2, MSG_OPEN = 3;
    private static Messenger service;
    private static boolean binding;
    private static Context app;

    private static final Messenger replies = new Messenger(new Handler(Looper.getMainLooper()) {
        @Override
        public void handleMessage(Message m) {
            if (m.what != MSG_OPEN || app == null) return;
            int slot = m.arg2;
            Intent i = new Intent().setClassName(PKG, slot > 0
                    ? String.format(java.util.Locale.ROOT, PKG + ".LinuxWin%02d", slot) : PKG + ".LinuxWindowActivity")
                    .putExtra("id", m.arg1)
                    .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK | Intent.FLAG_ACTIVITY_NEW_DOCUMENT | Intent.FLAG_ACTIVITY_MULTIPLE_TASK);
            try { app.startActivity(i); } catch (Exception e) { android.util.Log.w("gbos-linux-wm", "finestra", e); }
        }
    });

    private static final ServiceConnection conn = new ServiceConnection() {
        @Override
        public void onServiceConnected(ComponentName n, IBinder b) {
            synchronized (LinuxWinLink.class) { service = new Messenger(b); binding = false; }
            Message h = Message.obtain(null, MSG_HELLO);
            h.replyTo = replies;
            try { service.send(h); } catch (RemoteException ignored) { }
            sendCatalog(app);
        }

        @Override
        public void onServiceDisconnected(ComponentName n) { synchronized (LinuxWinLink.class) { service = null; } }

        @Override
        public void onBindingDied(ComponentName n) {
            synchronized (LinuxWinLink.class) { service = null; binding = false; }
            try { app.unbindService(this); } catch (Exception ignored) { }
        }
    };

    static boolean installed(Context c) {
        try { c.getPackageManager().getPackageInfo(PKG, 0); return true; } catch (Exception e) { return false; }
    }

    /** Collega (una volta) il servizio dell'app delle finestre. */
    static synchronized void ensure(Context c) {
        app = c.getApplicationContext();
        if (service != null || binding || !installed(app)) return;
        binding = app.bindService(new Intent().setClassName(PKG, PKG + ".WmService"), conn, Context.BIND_AUTO_CREATE);
    }

    /** Catalogo per l'app delle finestre (dopo ogni publish dei posti). */
    static void sendCatalog(Context c) {
        Messenger s;
        synchronized (LinuxWinLink.class) { s = service; }
        if (s == null || c == null) return;
        List<LinuxApps.App> apps = LinuxApps.read(c);
        String[] ids = new String[apps.size()], names = new String[apps.size()];
        int[] slots = new int[apps.size()];
        for (int i = 0; i < apps.size(); i++) {
            ids[i] = apps.get(i).id; names[i] = apps.get(i).name; slots[i] = LinuxApps.slotOf(c, apps.get(i).id);
        }
        Message m = Message.obtain(null, MSG_CATALOG);
        Bundle b = new Bundle();
        b.putStringArray("ids", ids); b.putStringArray("names", names); b.putIntArray("slots", slots);
        m.setData(b);
        try { s.send(m); } catch (RemoteException ignored) { }
    }
}
