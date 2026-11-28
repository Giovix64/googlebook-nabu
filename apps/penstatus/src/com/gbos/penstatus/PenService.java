package com.gbos.penstatus;

import android.app.Notification;
import android.app.NotificationChannel;
import android.app.NotificationManager;
import android.app.Service;
import android.content.Intent;
import android.os.Handler;
import android.os.IBinder;
import android.os.Looper;
import java.io.BufferedReader;
import java.io.InputStreamReader;

/**
 * Shows the Xiaomi Pad 5 pen dock / charge state as notifications.
 * State comes from the property debug.gbos.pen = "<docked> <charging> <level>",
 * written by the vendor helper gbos-pen-state.sh (root, reads the pen drivers).
 */
public class PenService extends Service {
    private static final String CH_STATUS = "pen_status";
    private static final String CH_MONITOR = "pen_monitor";
    private static final int ID_MONITOR = 1, ID_STATUS = 2;
    private final Handler h = new Handler(Looper.getMainLooper());
    private NotificationManager nm;
    private String last = "";

    @Override
    public void onCreate() {
        nm = getSystemService(NotificationManager.class);
        nm.createNotificationChannel(new NotificationChannel(CH_STATUS, "Pen status",
                NotificationManager.IMPORTANCE_DEFAULT));
        NotificationChannel mon = new NotificationChannel(CH_MONITOR, "Pen monitor",
                NotificationManager.IMPORTANCE_MIN);
        mon.setShowBadge(false);
        nm.createNotificationChannel(mon);
        startForeground(ID_MONITOR, new Notification.Builder(this, CH_MONITOR)
                .setSmallIcon(R.drawable.ic_pen).setContentTitle("Pen monitor")
                .setContentText("Watching the stylus dock").setOngoing(true).build());
        h.post(poll);
        h.post(updates);
    }

    /** Update check: at start, then every 6 hours (network on a background thread). */
    private final Runnable updates = new Runnable() {
        @Override public void run() {
            new Thread(() -> UpdateChecker.check(PenService.this)).start();
            h.postDelayed(this, 6 * 60 * 60 * 1000L);
        }
    };

    private final Runnable poll = new Runnable() {
        @Override public void run() {
            String s = prop("debug.gbos.pen");
            if (!s.equals(last)) { update(last, s); last = s; }
            h.postDelayed(this, 2000);
        }
    };

    private void update(String prev, String cur) {
        String[] p = cur.split(" ");
        if (p.length < 3) return;
        boolean docked = p[0].equals("1"), charging = p[1].equals("1");
        int level = parse(p[2]);
        boolean wasDocked = prev.startsWith("1");
        Notification.Builder b = new Notification.Builder(this, CH_STATUS)
                .setSmallIcon(R.drawable.ic_pen).setOnlyAlertOnce(true);
        if (docked) {
            String text = charging ? "Charging · " + level + "%"
                    : (level > 0 ? "Charged · " + level + "%" : "Connected");
            b.setContentTitle("Pen attached").setContentText(text).setOngoing(true);
            if (charging && level > 0) b.setProgress(100, level, false);
            nm.notify(ID_STATUS, b.build());
        } else if (wasDocked) {
            b.setContentTitle("Pen detached")
             .setContentText(level > 0 ? "Battery · " + level + "%" : "Pen removed from the dock")
             .setTimeoutAfter(5000).setAutoCancel(true);
            nm.notify(ID_STATUS, b.build());
        }
    }

    private static int parse(String s) {
        try { return Integer.parseInt(s.trim()); } catch (Exception e) { return 0; }
    }

    private static String prop(String name) {
        try {
            Process pr = Runtime.getRuntime().exec(new String[] {"/system/bin/getprop", name});
            BufferedReader r = new BufferedReader(new InputStreamReader(pr.getInputStream()));
            String l = r.readLine();
            pr.waitFor();
            return l == null ? "" : l.trim();
        } catch (Exception e) { return ""; }
    }

    @Override public int onStartCommand(Intent i, int f, int id) { return START_STICKY; }
    @Override public IBinder onBind(Intent i) { return null; }
}
