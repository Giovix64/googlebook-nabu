package com.gbos.penstatus;

import android.app.Notification;
import android.app.NotificationChannel;
import android.app.NotificationManager;
import android.content.Context;
import android.util.Base64;
import java.io.ByteArrayOutputStream;
import java.io.InputStream;
import java.net.HttpURLConnection;
import java.net.URL;
import java.security.KeyFactory;
import java.security.PublicKey;
import java.security.Signature;
import java.security.spec.X509EncodedKeySpec;
import java.util.Properties;
import org.json.JSONObject;

/**
 * Checks the project's update server (Hetzner Storage Box, read-only WebDAV sub-account) for a newer
 * Googlebook OS release. latest.json is accepted only if its Ed25519 signature matches the public key
 * embedded in the app (assets/update_pub.der); server URL and read-only credentials come from
 * assets/update.conf, generated at build time and never committed.
 */
final class UpdateChecker {
    private static final String CH = "updates";
    private static final int ID = 3;

    /** Runs on a background thread. */
    static void check(Context c) {
        try {
            Properties conf = new Properties();
            try (InputStream in = c.getAssets().open("update.conf")) { conf.load(in); }
            String base = conf.getProperty("url"), user = conf.getProperty("user"), pass = conf.getProperty("pass");
            if (base == null || user == null || pass == null) return;
            String auth = "Basic " + Base64.encodeToString((user + ":" + pass).getBytes("UTF-8"), Base64.NO_WRAP);
            byte[] json = get(base + "/latest.json", auth), sig = get(base + "/latest.json.sig", auth);
            if (!verify(c, json, sig)) return;                       // not signed by us: ignore
            JSONObject o = new JSONObject(new String(json, "UTF-8"));
            String latest = o.getString("version"), installed = installedVersion();
            c.getSharedPreferences("updates", Context.MODE_PRIVATE).edit()
                    .putString("latest", latest).putLong("checked", System.currentTimeMillis()).apply();
            if (compare(latest, installed) <= 0) return;
            NotificationManager nm = c.getSystemService(NotificationManager.class);
            nm.createNotificationChannel(new NotificationChannel(CH, "System updates",
                    NotificationManager.IMPORTANCE_DEFAULT));
            String notes = o.optString("notes", "");
            nm.notify(ID, new Notification.Builder(c, CH).setSmallIcon(R.drawable.ic_pen)
                    .setContentTitle("Googlebook OS " + latest + " available")
                    .setContentText("You have " + installed + (notes.isEmpty() ? "" : " · " + notes))
                    .setStyle(new Notification.BigTextStyle().bigText("Installed: " + installed
                            + "\nNew: " + latest + (notes.isEmpty() ? "" : "\n" + notes)
                            + "\nInstall it with the web installer (Update mode keeps your data)."))
                    .setOnlyAlertOnce(true).build());
        } catch (Exception ignored) { }   // offline, server unreachable, bad data: try again later
    }

    private static byte[] get(String url, String auth) throws Exception {
        HttpURLConnection h = (HttpURLConnection) new URL(url).openConnection();
        h.setRequestProperty("Authorization", auth);
        h.setConnectTimeout(15000); h.setReadTimeout(30000);
        try (InputStream in = h.getInputStream()) {
            ByteArrayOutputStream out = new ByteArrayOutputStream();
            byte[] b = new byte[8192]; int n;
            while ((n = in.read(b)) > 0 && out.size() < (1 << 20)) out.write(b, 0, n);
            return out.toByteArray();
        } finally { h.disconnect(); }
    }

    private static boolean verify(Context c, byte[] data, byte[] sig) throws Exception {
        byte[] der;
        try (InputStream in = c.getAssets().open("update_pub.der")) { der = in.readAllBytes(); }
        PublicKey k = KeyFactory.getInstance("Ed25519").generatePublic(new X509EncodedKeySpec(der));
        Signature s = Signature.getInstance("Ed25519");
        s.initVerify(k); s.update(data);
        return s.verify(sig);
    }

    static String installedVersion() {
        try {
            Process p = Runtime.getRuntime().exec(new String[] {"/system/bin/getprop", "ro.vendor.gbos.version"});
            String v = new String(p.getInputStream().readAllBytes()).trim();
            p.waitFor();
            return v.isEmpty() ? "0.1.1" : v;    // releases before the property existed
        } catch (Exception e) { return "0.1.1"; }
    }

    /** "0.1.10" > "0.1.9" */
    static int compare(String a, String b) {
        String[] x = a.split("\\."), y = b.split("\\.");
        for (int i = 0; i < Math.max(x.length, y.length); i++) {
            int p = i < x.length ? Integer.parseInt(x[i].replaceAll("\\D", "")) : 0;
            int q = i < y.length ? Integer.parseInt(y[i].replaceAll("\\D", "")) : 0;
            if (p != q) return Integer.compare(p, q);
        }
        return 0;
    }
}
