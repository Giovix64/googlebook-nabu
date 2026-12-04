package com.gbos.linuxwindows;

import android.app.Service;
import android.content.Intent;
import android.os.Bundle;
import android.os.Handler;
import android.os.IBinder;
import android.os.Looper;
import android.os.Message;
import android.os.Messenger;
import android.os.RemoteException;

/**
 * Collegamento con il Device helper (stessa firma, permesso com.gbos.linuxwindows.BIND): finché è collegato questa
 * app resta attiva e il ponte con gbos-wm (LinuxWm) è in ascolto.
 *   MSG_CATALOG  Device helper -> qui: app Linux (ids, names, slots)
 *   MSG_HELLO    Device helper -> qui: replyTo = dove chiedere di aprire le finestre
 *   MSG_OPEN     qui -> Device helper: arg1 = id finestra X, arg2 = posto LinuxWinNN (0 = generico)
 */
public class WmService extends Service {
    static final int MSG_CATALOG = 1, MSG_HELLO = 2, MSG_OPEN = 3;
    private static volatile Messenger client;

    private final Messenger messenger = new Messenger(new Handler(Looper.getMainLooper()) {
        @Override
        public void handleMessage(Message m) {
            if (m.what == MSG_HELLO) client = m.replyTo;
            else if (m.what == MSG_CATALOG) {
                Bundle b = m.getData();
                String[] ids = b.getStringArray("ids"), names = b.getStringArray("names");
                int[] slots = b.getIntArray("slots");
                if (ids != null && names != null && slots != null && ids.length == names.length && ids.length == slots.length)
                    Catalog.save(WmService.this, ids, names, slots);
            }
        }
    });

    @Override
    public void onCreate() {
        super.onCreate();
        try { LinuxWm.start(this); } catch (java.io.IOException e) { android.util.Log.w("gbos-linux-wm", "socket", e); }
    }

    @Override
    public IBinder onBind(Intent i) { return messenger.getBinder(); }

    /** Chiede al Device helper di aprire la finestra; false se non è collegato. */
    static boolean openWindow(int id, int slot) {
        Messenger c = client;
        if (c == null) return false;
        try { c.send(Message.obtain(null, MSG_OPEN, id, slot)); return true; }
        catch (RemoteException e) { client = null; return false; }
    }
}
