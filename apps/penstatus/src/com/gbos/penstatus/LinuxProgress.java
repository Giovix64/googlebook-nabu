package com.gbos.penstatus;

import android.app.Notification;
import android.app.NotificationChannel;
import android.app.NotificationManager;
import android.app.PendingIntent;
import android.content.Context;
import android.content.Intent;
import java.io.File;
import java.nio.file.Files;

/**
 * Avanzamento dell'installazione di Linux: notifica in corso con barra (aggiornata ogni secondo, si può seguire da
 * qualsiasi app; su Android 16+ chiesta come "Live Update", chip nella barra di stato) finché gbos-linux lavora.
 * Fonte: files/ota/linux_progress ("<pct> <fase>", scritto da gbos-linux) e linux_status; il download dell'archivio
 * lo riporta LinuxActivity con download().
 */
final class LinuxProgress {
    private static final String CH = "linux_setup";
    private static final int ID = 4101;
    private static Thread watcher;
    static volatile int downloadPct = -1;   // 0..100 durante il download (LinuxActivity), -1 altrimenti

    /** Stato leggibile: {percentuale 0..100 o -1, testo della fase}. */
    static Object[] read(Context c) {
        if (downloadPct >= 0) return new Object[]{downloadPct * 10 / 100, c.getString(LinuxActivity.importing
                ? R.string.linux_term_copying : R.string.linux_term_downloading)};
        String ph = "extract"; int pct = -1;
        try {
            String[] p = new String(Files.readAllBytes(new File(c.getExternalFilesDir(null), "ota/linux_progress").toPath()),
                    "UTF-8").trim().split(" ");
            pct = Math.max(0, Math.min(100, Integer.parseInt(p[0])));
            if (p.length > 1) ph = p[1];
        } catch (Exception ignored) { }
        int res;
        switch (ph) {
            case "update": res = R.string.linux_phase_update; break;
            case "base": res = R.string.linux_phase_base; break;
            case "extra": res = R.string.linux_phase_extra; break;
            case "done": res = R.string.linux_term_starting; break;
            case "remove": res = R.string.linux_term_removing; break;
            default: res = R.string.linux_phase_extract;
        }
        // il download pesa il primo 10%: l'installazione scala sul resto
        return new Object[]{pct < 0 ? -1 : 10 + pct * 90 / 100, c.getString(res)};
    }

    static synchronized void watch(Context ctx) {
        if (watcher != null && watcher.isAlive()) return;
        final Context c = ctx.getApplicationContext();
        NotificationManager nm = c.getSystemService(NotificationManager.class);
        nm.createNotificationChannel(new NotificationChannel(CH, c.getString(R.string.linux_term_installing),
                NotificationManager.IMPORTANCE_LOW));
        PendingIntent open = PendingIntent.getActivity(c, 0, new Intent().setClassName(c,
                "com.gbos.penstatus.LinuxActivity").addFlags(Intent.FLAG_ACTIVITY_NEW_TASK), PendingIntent.FLAG_IMMUTABLE);
        watcher = new Thread(() -> {
            for (int idle = 0; idle < 30; ) {
                String st = LinuxApps.status(c);
                boolean busy = downloadPct >= 0 || st.equals("installing");
                if (!busy) { idle++; sleep(1000); if (!st.equals("none")) break; continue; }
                idle = 0;
                Object[] p = read(c);
                int pct = (Integer) p[0];
                Notification.Builder b = new Notification.Builder(c, CH)
                        .setSmallIcon(R.drawable.ic_terminal).setContentTitle(c.getString(R.string.linux_term_installing))
                        .setContentText((String) p[1] + (pct >= 0 ? " · " + pct + "%" : ""))
                        .setProgress(100, Math.max(pct, 0), pct < 0).setOngoing(true).setOnlyAlertOnce(true)
                        .setContentIntent(open).setCategory(Notification.CATEGORY_PROGRESS);
                try {   // Android 16+: Live Update (chip nella barra di stato), se il sistema lo concede
                    Notification.Builder.class.getMethod("setRequestPromotedOngoing", boolean.class).invoke(b, true);
                    if (pct >= 0) Notification.Builder.class.getMethod("setShortCriticalText", String.class).invoke(b, pct + "%");
                } catch (Exception ignored) { }
                nm.notify(ID, b.build());
                sleep(1000);
            }
            nm.cancel(ID);
        }, "linux-progress");
        watcher.start();
    }

    private static void sleep(long ms) { try { Thread.sleep(ms); } catch (InterruptedException ignored) { } }
}
