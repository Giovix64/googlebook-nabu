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
    private static final String CH_CAMERA = "camera_status";
    private static final int ID_MONITOR = 1, ID_STATUS = 2, ID_CAMERA = 3;
    private final Handler h = new Handler(Looper.getMainLooper());
    private NotificationManager nm;
    private String last = "";
    // una sola per processo e mai chiusa: LocalServerSocket.close() non libera il nome finché accept() è bloccata,
    // e un PenService ricreato riprovava ogni 2 s ("Address already in use", stack trace nel log)
    private static LinuxAudio linuxAudio;
    private static boolean linuxAudioFailed;
    private int lastNight = -1;

    @Override
    public void onCreate() {
        nm = getSystemService(NotificationManager.class);
        // app Linux nel launcher: dopo un aggiornamento del Device helper Android toglie gli overlay con nomi e icone
        // dei posti (tornerebbero tutti "Linux"); publish li ricrea se mancano
        new Thread(() -> { try { LinuxApps.publish(this); } catch (Exception ignored) { } }, "linux-apps").start();
        LinuxKeyboard.enable(this);   // accessibility service: pen button shortcuts (PenButtons), Linux keyboard
        nm.createNotificationChannel(new NotificationChannel(CH_STATUS, "Pen status",
                NotificationManager.IMPORTANCE_DEFAULT));
        NotificationChannel mon = new NotificationChannel(CH_MONITOR, "Pen monitor",
                NotificationManager.IMPORTANCE_MIN);
        mon.setShowBadge(false);
        nm.createNotificationChannel(mon);
        startForeground(ID_MONITOR, new Notification.Builder(this, CH_MONITOR)
                .setSmallIcon(R.drawable.ic_pen).setContentTitle("Pen monitor")
                .setContentText("Watching the stylus dock").setOngoing(true).build());
        nm.createNotificationChannel(new NotificationChannel(CH_CAMERA, "Camera status",
                NotificationManager.IMPORTANCE_LOW));
        h.post(poll);
        h.post(updates);
        h.post(camera);
        UpdateChecker.sContext = getApplicationContext();
        h.postDelayed(welcome, 3000);
    }

    /**
     * Welcome back after a system update: as soon as gbos-ota has written the installed version (a few seconds
     * after boot), at most for 2 minutes.
     */
    private int welcomeTries;
    private final Runnable welcome = new Runnable() {
        @Override public void run() {
            if (!UpdateChecker.installedVersion().equals("0.1.0")) { SetupActivity.showIfUpdated(PenService.this); return; }
            if (++welcomeTries < 60) h.postDelayed(this, 2000);
        }
    };

    /** Update check: at start, then every 6 hours (network on a background thread). */
    private final Runnable updates = new Runnable() {
        @Override public void run() {
            if (getSharedPreferences("updates", MODE_PRIVATE).getBoolean("auto", true))   // choice made in setup
                new Thread(() -> UpdateChecker.check(PenService.this)).start();
            h.postDelayed(this, 6 * 60 * 60 * 1000L);
        }
    };

    private final Runnable poll = new Runnable() {
        @Override public void run() {
            String s = prop("debug.gbos.pen");
            if (!s.equals(last)) { update(last, s); last = s; }
            LinuxWinLink.ensure(PenService.this);   // finestre delle app Linux (app separata)
            // tema scuro/chiaro delle app Linux come quello di Android (gbos-ota -> gbos-linux theme)
            int night = getResources().getConfiguration().uiMode & android.content.res.Configuration.UI_MODE_NIGHT_MASK;
            if (night != lastNight) {
                lastNight = night;
                final String t = night == android.content.res.Configuration.UI_MODE_NIGHT_YES ? "dark" : "light";
                new Thread(() -> LinuxApps.request(PenService.this, "linux_theme", t), "linux-theme").start();
            }
            boolean linuxRunning = LinuxApps.status(PenService.this).equals("running");
            if (linuxRunning && linuxAudio == null && !linuxAudioFailed) {
                try { linuxAudio = new LinuxAudio(); }
                catch (java.io.IOException e) {
                    linuxAudioFailed = true;
                    android.util.Log.w("GbosLinuxAudio", "Cannot listen for Linux audio: " + e.getMessage());
                }
            }
            h.postDelayed(this, 2000);
        }
    };

    /**
     * After boot the cameras need a few seconds (modules, virtual webcams, provider) before the Camera app can use
     * them: gbos-camera sets debug.gbos.camera = starting / ready / failed. Shown only while starting.
     */
    private boolean cameraShown;
    private int cameraPolls;
    private final Runnable camera = new Runnable() {
        @Override public void run() {
            String s = prop("debug.gbos.camera");
            if (s.equals("starting")) {
                if (!cameraShown) {
                    nm.notify(ID_CAMERA, new Notification.Builder(PenService.this, CH_CAMERA)
                            .setSmallIcon(R.drawable.ic_info).setContentTitle("Camera starting")
                            .setContentText("The cameras will be ready in a few seconds")
                            .setOngoing(true).setOnlyAlertOnce(true).build());
                    cameraShown = true;
                }
            } else if (cameraShown) {
                nm.cancel(ID_CAMERA);
                cameraShown = false;
                if (s.equals("failed"))
                    nm.notify(ID_CAMERA, new Notification.Builder(PenService.this, CH_CAMERA)
                            .setSmallIcon(R.drawable.ic_error).setContentTitle("Camera not available")
                            .setContentText("The cameras could not be started; restart the tablet")
                            .setAutoCancel(true).build());
            }
            /* every 2 s while starting (or not started yet), for at most 3 minutes after the service starts */
            if ((s.isEmpty() || s.equals("starting")) && ++cameraPolls < 90) h.postDelayed(this, 2000);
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

    @Override public void onDestroy() {
        h.removeCallbacksAndMessages(null);
        super.onDestroy();
    }

    @Override public int onStartCommand(Intent i, int f, int id) { return START_STICKY; }
    @Override public IBinder onBind(Intent i) { return null; }
}
