package com.gbos.cast;

import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;
import android.content.IntentFilter;
import android.media.projection.MediaProjection;
import android.net.wifi.WifiManager;
import android.net.wifi.WpsInfo;
import android.net.wifi.p2p.WifiP2pConfig;
import android.net.wifi.p2p.WifiP2pDevice;
import android.net.wifi.p2p.WifiP2pDeviceList;
import android.net.wifi.p2p.WifiP2pInfo;
import android.net.wifi.p2p.WifiP2pManager;
import android.net.wifi.p2p.WifiP2pWfdInfo;
import android.os.Handler;
import android.os.Looper;
import android.os.PowerManager;
import android.util.Log;
import java.io.File;
import java.io.FileOutputStream;
import java.nio.file.Files;
import java.util.ArrayList;
import java.util.List;
import java.util.concurrent.CopyOnWriteArrayList;

/**
 * Screen cast state for the whole app (one per process): Wi-Fi Direct discovery of Miracast displays, connection,
 * the RTSP session and the media pipeline. The UI, the tile and the notification just watch it.
 *
 * Android keeps the Wi-Fi Display information element for system code (CONFIGURE_WIFI_DISPLAY is signature-only):
 * the vendor helper gbos-ota.sh (root) sets it in wpa_supplicant when files/ota/wfd says "on" (status in wfd_status).
 */
final class Cast {
    static final String TAG = "GbosCast";
    static final int IDLE = 0, SEARCHING = 1, CONNECTING = 2, STARTING = 3, CASTING = 4;

    interface Listener { void changed(); }

    private static Cast inst;
    static synchronized Cast get(Context c) {
        if (inst == null) inst = new Cast(c.getApplicationContext());
        return inst;
    }

    Context ctx;   // not final: the timeout lambdas below read it
    private final Handler h = new Handler(Looper.getMainLooper());
    private final List<Listener> listeners = new CopyOnWriteArrayList<>();
    private final WifiP2pManager p2p;
    private WifiP2pManager.Channel ch;
    private boolean receiverOn, searching;
    private int watchers;

    volatile int state = IDLE;
    volatile String target = "", detail = "", lastError = "";
    final List<WifiP2pDevice> displays = new ArrayList<>();

    private WfdSession session;
    private MediaPipe pipe;
    private RtpSender rtp;
    private MediaProjection projection;
    private String targetAddr;
    private PowerManager.WakeLock wake;
    private WifiManager.WifiLock wifiLock;
    private long castStart;

    private Cast(Context c) {
        ctx = c;
        p2p = c.getSystemService(WifiP2pManager.class);
    }

    void listen(Listener l) { listeners.add(l); }
    void unlisten(Listener l) { listeners.remove(l); }
    private void changed() { h.post(() -> { for (Listener l : listeners) l.changed(); }); }

    boolean active() { return state == CONNECTING || state == STARTING || state == CASTING; }
    long castingSinceMs() { return castStart; }
    long sentBytes() { RtpSender r = rtp; return r == null ? 0 : r.sentBytes; }
    String soundMode() { MediaPipe p = pipe; return p == null ? "" : p.soundMode; }

    // ------------------------------------------------------------------ root helper (wpa_supplicant WFD IE)

    private File ota() {
        File d = new File(ctx.getExternalFilesDir(null), "ota");
        d.mkdirs();
        return d;
    }

    void wfd(boolean on) {
        try (FileOutputStream o = new FileOutputStream(new File(ota(), "wfd"), false)) {
            o.write(((on ? "on " : "off ") + System.currentTimeMillis()).getBytes());
        } catch (Exception e) { Log.w(TAG, "wfd flag", e); }
    }

    /** "on", "off", "error" or "" (helper not there yet). */
    String wfdStatus() {
        try { return new String(Files.readAllBytes(new File(ota(), "wfd_status").toPath())).trim(); }
        catch (Exception e) { return ""; }
    }

    // ------------------------------------------------------------------ discovery

    /** The UI is visible: look for displays until it goes away. */
    void watch() {
        watchers++;
        ensureChannel();
        wfd(true);
        if (state == IDLE) { state = SEARCHING; changed(); }
        if (!searching) { searching = true; h.post(discoverLoop); }
    }

    void unwatch() {
        if (--watchers > 0) return;
        watchers = 0;
        searching = false;
        h.removeCallbacks(discoverLoop);
        if (p2p != null && ch != null && !active()) {
            p2p.stopPeerDiscovery(ch, null);
            wfd(false);
        }
        if (state == SEARCHING) { state = IDLE; changed(); }
    }

    private final Runnable discoverLoop = new Runnable() {
        @Override public void run() {
            if (!searching) return;
            if (!active() && p2p != null && ch != null) {
                try {
                    p2p.discoverPeers(ch, new WifiP2pManager.ActionListener() {
                        @Override public void onSuccess() { }
                        @Override public void onFailure(int reason) { Log.i(TAG, "discoverPeers " + reason); }
                    });
                } catch (SecurityException e) {
                    lastError = "perm";
                    changed();
                }
            }
            h.postDelayed(this, 25000);
        }
    };

    private void ensureChannel() {
        if (p2p == null) return;
        if (ch == null) ch = p2p.initialize(ctx, Looper.getMainLooper(), () -> ch = null);
        if (!receiverOn) {
            IntentFilter f = new IntentFilter();
            f.addAction(WifiP2pManager.WIFI_P2P_PEERS_CHANGED_ACTION);
            f.addAction(WifiP2pManager.WIFI_P2P_CONNECTION_CHANGED_ACTION);
            f.addAction(WifiP2pManager.WIFI_P2P_STATE_CHANGED_ACTION);
            ctx.registerReceiver(rx, f, Context.RECEIVER_NOT_EXPORTED);
            receiverOn = true;
        }
    }

    private final BroadcastReceiver rx = new BroadcastReceiver() {
        @Override public void onReceive(Context c, Intent i) {
            String a = i.getAction();
            if (WifiP2pManager.WIFI_P2P_PEERS_CHANGED_ACTION.equals(a)) {
                WifiP2pDeviceList l = i.getParcelableExtra(WifiP2pManager.EXTRA_P2P_DEVICE_LIST, WifiP2pDeviceList.class);
                if (l != null) peers(l);
            } else if (WifiP2pManager.WIFI_P2P_CONNECTION_CHANGED_ACTION.equals(a)) {
                WifiP2pInfo info = i.getParcelableExtra(WifiP2pManager.EXTRA_WIFI_P2P_INFO, WifiP2pInfo.class);
                connectionChanged(info);
            } else if (WifiP2pManager.WIFI_P2P_STATE_CHANGED_ACTION.equals(a)) {
                int s = i.getIntExtra(WifiP2pManager.EXTRA_WIFI_STATE, WifiP2pManager.WIFI_P2P_STATE_DISABLED);
                if (s == WifiP2pManager.WIFI_P2P_STATE_DISABLED && active()) stop(ctx.getString(R.string.err_wifi_off), true);
                // P2P (re)enabled: wpa_supplicant may have restarted, set the WFD element again
                if (s == WifiP2pManager.WIFI_P2P_STATE_ENABLED && (watchers > 0 || active())) wfd(true);
            }
        }
    };

    private void peers(WifiP2pDeviceList l) {
        List<WifiP2pDevice> found = new ArrayList<>();
        for (WifiP2pDevice d : l.getDeviceList()) {
            WifiP2pWfdInfo w = d.getWfdInfo();
            if (w == null || !w.isEnabled()) continue;
            int t = w.getDeviceType();
            if (t == WifiP2pWfdInfo.DEVICE_TYPE_PRIMARY_SINK || t == WifiP2pWfdInfo.DEVICE_TYPE_SECONDARY_SINK
                    || t == WifiP2pWfdInfo.DEVICE_TYPE_SOURCE_OR_PRIMARY_SINK) found.add(d);
        }
        synchronized (displays) { displays.clear(); displays.addAll(found); }
        changed();
    }

    static String name(WifiP2pDevice d) {
        return d.deviceName == null || d.deviceName.isEmpty() ? d.deviceAddress : d.deviceName;
    }

    WifiP2pDevice find(String addr) {
        synchronized (displays) {
            for (WifiP2pDevice d : displays) if (d.deviceAddress.equals(addr)) return d;
        }
        return null;
    }

    // ------------------------------------------------------------------ connection

    /** Called by CastService once it is in the foreground and holds the projection. */
    void connect(String addr, String name, MediaProjection mp) {
        if (active()) stopQuietly();
        ensureChannel();
        projection = mp;
        targetAddr = addr;
        target = name;
        lastError = "";
        detail = "";
        state = CONNECTING;
        changed();
        wfd(true);
        try {
            session = new WfdSession(sessionCb, 120_000);
            session.start();
        } catch (Exception e) {
            stop(ctx.getString(R.string.err_port), true);
            return;
        }
        WifiP2pConfig cfg = new WifiP2pConfig();
        cfg.deviceAddress = addr;
        cfg.wps.setup = WpsInfo.PBC;
        cfg.groupOwnerIntent = 0;          // displays usually want to be the group owner
        try {
            p2p.connect(ch, cfg, new WifiP2pManager.ActionListener() {
                @Override public void onSuccess() { }
                @Override public void onFailure(int reason) {
                    stop(ctx.getString(reason == WifiP2pManager.BUSY ? R.string.err_busy : R.string.err_connect), true);
                }
            });
        } catch (SecurityException e) {
            stop(ctx.getString(R.string.err_perm), true);
            return;
        }
        h.postDelayed(connectTimeout, 60000);
    }

    private final Runnable connectTimeout = () -> {
        if (state == CONNECTING) stop(ctx.getString(R.string.err_timeout), true);
    };

    private void connectionChanged(WifiP2pInfo info) {
        if (info == null) return;
        if (info.groupFormed && state == CONNECTING) {
            h.removeCallbacks(connectTimeout);
            state = STARTING;
            changed();
            h.postDelayed(connectTimeout2, 45000);
        } else if (!info.groupFormed && (state == STARTING || state == CASTING)) {
            stop(ctx.getString(R.string.err_lost), state == STARTING);
        }
    }

    private final Runnable connectTimeout2 = () -> {
        if (state == STARTING) stop(ctx.getString(R.string.err_no_session), true);
    };

    private final WfdSession.Callbacks sessionCb = new WfdSession.Callbacks() {
        @Override public void onSinkConnected(String ip) {
            h.post(() -> { if (state == CONNECTING) { h.removeCallbacks(connectTimeout); state = STARTING; changed(); } });
        }

        @Override public void onNegotiated(WfdSession.Params p) { detail = p.describe(); changed(); }

        @Override public void onPlay(WfdSession.Params p) {
            try {
                rtp = new RtpSender(p.rtp());
                TsMux mux = new TsMux(rtp, p.lpcm);
                pipe = new MediaPipe(ctx, projection, mux, p);
                pipe.start();
            } catch (Exception e) {
                Log.w(TAG, "pipeline", e);
                h.post(() -> stop(ctx.getString(R.string.err_encoder), true));
                return;
            }
            h.post(() -> {
                h.removeCallbacks(connectTimeout2);
                state = CASTING;
                castStart = System.currentTimeMillis();
                locks(true);
                changed();
            });
        }

        @Override public void onIdrRequest() { MediaPipe m = pipe; if (m != null) m.requestIdr(); }

        @Override public void onEnded(String reason, boolean error) { h.post(() -> stop(reason, error)); }
    };

    // ------------------------------------------------------------------ stop

    private boolean stopping;

    void stop(String reason, boolean error) {
        if (stopping) return;            // stopping the projection calls back here
        stopping = true;
        try { stopNow(reason, error); } finally { stopping = false; }
    }

    private void stopNow(String reason, boolean error) {
        boolean was = active();
        teardown();
        lastError = error ? reason : "";
        state = watchers > 0 ? SEARCHING : IDLE;
        if (!error && was) detail = reason;
        changed();
        ctx.stopService(new Intent(ctx, CastService.class));
        if (watchers > 0) { searching = true; h.removeCallbacks(discoverLoop); h.postDelayed(discoverLoop, 1500); }
        else wfd(false);
    }

    private void stopQuietly() { teardown(); }

    private void teardown() {
        h.removeCallbacks(connectTimeout);
        h.removeCallbacks(connectTimeout2);
        locks(false);
        if (session != null) { session.stop(); session = null; }
        if (pipe != null) { pipe.stop(); pipe = null; }
        if (rtp != null) { rtp.close(); rtp = null; }
        if (p2p != null && ch != null) {
            p2p.cancelConnect(ch, null);
            p2p.removeGroup(ch, null);
        }
        if (projection != null) {
            MediaProjection mp = projection;
            projection = null;
            try { mp.stop(); } catch (Exception ignored) { }
        }
        castStart = 0;
    }

    private void locks(boolean on) {
        if (on) {
            if (wake == null) {
                wake = ctx.getSystemService(PowerManager.class).newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "gbos:cast");
                wake.setReferenceCounted(false);
            }
            wake.acquire(6 * 3600_000L);
            if (wifiLock == null) {
                wifiLock = ctx.getSystemService(WifiManager.class)
                        .createWifiLock(WifiManager.WIFI_MODE_FULL_LOW_LATENCY, "gbos:cast");
                wifiLock.setReferenceCounted(false);
            }
            try { wifiLock.acquire(); } catch (Exception ignored) { }
        } else {
            if (wake != null && wake.isHeld()) wake.release();
            if (wifiLock != null && wifiLock.isHeld()) wifiLock.release();
        }
    }

    String targetAddr() { return targetAddr; }
}
