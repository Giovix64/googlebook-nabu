package com.gbos.penstatus;

import android.app.Notification;
import android.app.NotificationChannel;
import android.app.NotificationManager;
import android.app.PendingIntent;
import android.content.Intent;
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
 * Update channels: stable (x.y.z), experimental (x.y.zE, tested by the developer, may have known issues) and
 * untested (x.y.zNT, just built). Each channel has its own signed pointer on the server (channels/<id>.json);
 * latest.json mirrors stable for apps that predate channels. Every pointer lists the known issues of that version
 * (docs/known-issues.json in the repository: severity, area, workaround) and one incremental package per recent
 * version, so updates are almost always incremental, also when switching channel.
 *
 * Checks the project's update server (Hetzner Storage Box, read-only WebDAV sub-account) for a newer
 * Googlebook OS release. latest.json is accepted only if its Ed25519 signature matches the public key
 * embedded in the app (assets/update_pub.der); server URL and read-only credentials come from
 * assets/update.conf, generated at build time and never committed.
 */
final class UpdateChecker {
    private static final String CH = "updates";
    private static final int ID = 3;

    static final String RELEASES = "https://github.com/Giovix64/googlebook-nabu/releases";
    static final String[] CHANNELS = {"stable", "experimental", "untested"};

    /** Channel chosen in the app; by default the one of the installed version (its suffix). */
    static String channel(Context c) {
        String ch = c.getSharedPreferences("updates", Context.MODE_PRIVATE).getString("channel", null);
        if (ch != null && java.util.Arrays.asList(CHANNELS).contains(ch)) return ch;
        String v = installedVersion();
        return v.endsWith("NT") ? "untested" : v.endsWith("E") ? "experimental" : "stable";
    }

    static String channelName(String ch) {
        return ch.equals("untested") ? "Not tested" : ch.equals("experimental") ? "Experimental" : "Stable";
    }

    /** Runs on a background thread. Returns null on success, otherwise a short error for the app screen. */
    static String check(Context c) {
        sContext = c.getApplicationContext();
        android.content.SharedPreferences prefs = c.getSharedPreferences("updates", Context.MODE_PRIVATE);
        try {
            Properties conf = new Properties();
            try (InputStream in = c.getAssets().open("update.conf")) { conf.load(in); }
            String base = conf.getProperty("url"), user = conf.getProperty("user"), pass = conf.getProperty("pass");
            if (base == null || user == null || pass == null || !base.startsWith("https://"))  // TLS only
                return fail(prefs, "Update server not configured in this build");
            String auth = "Basic " + Base64.encodeToString((user + ":" + pass).getBytes("UTF-8"), Base64.NO_WRAP);
            String ch = channel(c), path = "/channels/" + ch + ".json";
            byte[] json, sig;
            try {
                json = get(base + path, auth); sig = get(base + path + ".sig", auth);
            } catch (java.io.FileNotFoundException e) {     // channel not published yet
                if (!ch.equals("stable")) {
                    prefs.edit().remove("latest").remove("ota_request").remove("ota_request_inc").apply();
                    return fail(prefs, "Nothing published yet in the " + channelName(ch) + " channel");
                }
                json = get(base + "/latest.json", auth); sig = get(base + "/latest.json.sig", auth);
            }
            if (!verify(c, json, sig)) return fail(prefs, "Update info is not signed correctly: ignored");
            JSONObject o = new JSONObject(new String(json, "UTF-8"));
            String latest = o.getString("version"), installed = installedVersion();
            String notes = o.optString("notes", "");
            org.json.JSONArray issues = o.optJSONArray("issues"), fixed = o.optJSONArray("fixed");
            android.content.SharedPreferences.Editor ed = prefs.edit().putString("latest", latest)
                    .putString("notes", notes).putString("latest_channel", ch)
                    .putString("issues", issues == null ? "[]" : issues.toString())
                    .putString("fixed", fixed == null ? "[]" : fixed.toString())
                    .remove("error").putLong("checked", System.currentTimeMillis());
            JSONObject ota = o.optJSONObject("ota");     // pacchetto per l'installazione dal tablet (firmato)
            if (ota != null) {
                ed.putString("ota_request", request(base, auth, ota)).putLong("ota_size", ota.getLong("size"));
                JSONObject inc = ota.optJSONObject("incremental");   // only the blocks that changed
                org.json.JSONArray all = ota.optJSONArray("incrementals");   // one per recent version
                for (int i = 0; all != null && i < all.length(); i++)
                    if (all.getJSONObject(i).optString("from").equals(installed)) inc = all.getJSONObject(i);
                if (inc != null && inc.optString("from").equals(installed))
                    ed.putString("ota_request_inc", request(base, auth, inc)).putLong("ota_inc_size", inc.getLong("size"));
                else ed.remove("ota_request_inc").remove("ota_inc_size");
            } else ed.remove("ota_request").remove("ota_request_inc");
            ed.apply();
            NotificationManager nm = c.getSystemService(NotificationManager.class);
            if (compare(latest, installed) <= 0) { nm.cancel(ID); return null; }
            nm.createNotificationChannel(new NotificationChannel(CH, "System updates",
                    NotificationManager.IMPORTANCE_DEFAULT));
            PendingIntent open = PendingIntent.getActivity(c, 0, new Intent(c, MainActivity.class)
                    .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK), PendingIntent.FLAG_IMMUTABLE);
            PendingIntent install = PendingIntent.getActivity(c, 1, new Intent(c, MainActivity.class)
                    .putExtra(MainActivity.EXTRA_INSTALL, true).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
                    PendingIntent.FLAG_IMMUTABLE | PendingIntent.FLAG_UPDATE_CURRENT);
            nm.notify(ID, new Notification.Builder(c, CH).setSmallIcon(R.drawable.ic_update)
                    .setContentTitle("Googlebook OS " + latest + " available"
                            + (ch.equals("stable") ? "" : " (" + channelName(ch) + ")"))
                    .setContentText("You have " + installed + (notes.isEmpty() ? "" : " · " + notes))
                    .setStyle(new Notification.BigTextStyle().bigText("Installed: " + installed
                            + "\nNew: " + latest + (notes.isEmpty() ? "" : "\n" + notes)
                            + "\nTap Install to update now. Your apps and files are kept."))
                    .setContentIntent(open).setAutoCancel(false)
                    .addAction(new Notification.Action.Builder(null, "Install", install).build())
                    .setOnlyAlertOnce(true).build());
            return null;
        } catch (Exception e) {           // offline, server unreachable, bad data: try again later
            return fail(prefs, "Could not reach the update server");
        }
    }

    /** Request for the gbos-ota service: URL, size and update_engine headers of one payload. */
    private static String request(String base, String auth, JSONObject p) throws Exception {
        StringBuilder req = new StringBuilder("URL=" + base + "/" + p.getString("payload") + "\n");
        req.append("SIZE=").append(p.getLong("size")).append("\n");
        JSONObject pr = p.getJSONObject("properties");
        for (java.util.Iterator<String> it = pr.keys(); it.hasNext(); ) {
            String k = it.next();
            req.append(k).append("=").append(pr.get(k)).append("\n");
        }
        return req.append("AUTHORIZATION=").append(auth).append("\n").toString();
    }

    private static String fail(android.content.SharedPreferences prefs, String why) {
        prefs.edit().putString("error", why).putLong("checked", System.currentTimeMillis()).apply();
        return why;
    }

    static byte[] get(String url, String auth) throws Exception {
        HttpURLConnection h = (HttpURLConnection) new URL(url).openConnection();
        h.setInstanceFollowRedirects(false);
        h.setRequestProperty("Authorization", auth);
        h.setConnectTimeout(15000); h.setReadTimeout(30000);
        if (h.getResponseCode() == 404) { h.disconnect(); throw new java.io.FileNotFoundException(url); }
        try (InputStream in = h.getInputStream()) {
            ByteArrayOutputStream out = new ByteArrayOutputStream();
            byte[] b = new byte[8192]; int n;
            while ((n = in.read(b)) > 0 && out.size() < (1 << 20)) out.write(b, 0, n);
            return out.toByteArray();
        } finally { h.disconnect(); }
    }

    static boolean verify(Context c, byte[] data, byte[] sig) throws Exception {
        byte[] der;
        try (InputStream in = c.getAssets().open("update_pub.der")) { der = in.readAllBytes(); }
        PublicKey k = KeyFactory.getInstance("Ed25519").generatePublic(new X509EncodedKeySpec(der));
        Signature s = Signature.getInstance("Ed25519");
        s.initVerify(k); s.update(data);
        return s.verify(sig);
    }

    /** Installed Googlebook OS version: written by the vendor service gbos-ota in files/ota/version
     *  (apps can't read ro.vendor.gbos.version); "0.1.0" for builds that predate it. */
    static String installedVersion() {
        try {
            Process p = Runtime.getRuntime().exec(new String[] {"/system/bin/getprop", "ro.vendor.gbos.version"});
            String v = new String(p.getInputStream().readAllBytes()).trim();
            p.waitFor();
            if (!v.isEmpty()) return v;
        } catch (Exception ignored) { }
        if (sContext != null) {
            try {
                java.io.File f = new java.io.File(new java.io.File(sContext.getExternalFilesDir(null), "ota"), "version");
                String v = new String(java.nio.file.Files.readAllBytes(f.toPath()), "UTF-8").trim();
                if (v.matches("[0-9.]+(E|NT)?")) return v;
            } catch (Exception ignored) { }
        }
        return "0.1.0";
    }

    static Context sContext;

    /** Version without the channel suffix: "0.4.26E" -> "0.4.26". */
    static String base(String v) { return v.replaceAll("(E|NT)$", ""); }

    private static int rank(String v) { return v.endsWith("NT") ? 0 : v.endsWith("E") ? 1 : 2; }

    /** "0.1.10" > "0.1.9"; same number: untested (NT) < experimental (E) < stable. */
    static int compare(String a, String b) {
        String[] x = base(a).split("\\."), y = base(b).split("\\.");
        for (int i = 0; i < Math.max(x.length, y.length); i++) {
            int p = i < x.length ? num(x[i]) : 0, q = i < y.length ? num(y[i]) : 0;
            if (p != q) return Integer.compare(p, q);
        }
        return Integer.compare(rank(a), rank(b));
    }

    private static int num(String s) {
        String d = s.replaceAll("\\D", "");
        return d.isEmpty() ? 0 : Integer.parseInt(d);
    }
}
