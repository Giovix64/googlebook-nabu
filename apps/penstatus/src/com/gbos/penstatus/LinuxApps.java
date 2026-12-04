package com.gbos.penstatus;

import android.app.Activity;
import android.content.Context;
import android.content.Intent;
import android.content.pm.ShortcutManager;
import android.os.Bundle;
import android.os.Handler;
import android.os.Looper;
import java.io.File;
import java.io.FileOutputStream;
import java.nio.file.Files;
import java.util.ArrayList;
import java.util.List;

/**
 * App grafiche di Debian nel launcher di Googlebook OS.
 *
 * gbos-linux "apps" scrive il catalogo in files/linux/catalog (apps.tsv: id<TAB>nome, icons/<id>.png). Qui:
 *  - icone nel launcher: 24 posti (activity-alias LinuxApp01..24 in AndroidManifest.xml). gbos-linux (root) dà a
 *    ogni posto nome e icona dell'app (riga NN di apps.tsv) con overlay creati al volo e lo accende.
 *  - Launcher (attività invisibile): avvia Debian, il server X e l'app (files/ota/linux_cmd = app:<id>, eseguito
 *    da gbos-ota come root -> gbos-linux app <id>, come utente droid), poi porta in primo piano la finestra.
 */
public final class LinuxApps {
    static final class App { String id, name; File icon; }

    static File catalog(Context c) { return new File(c.getExternalFilesDir(null), "linux/catalog"); }

    static List<App> read(Context c) {
        List<App> list = new ArrayList<>();
        try {
            for (String l : Files.readAllLines(new File(catalog(c), "apps.tsv").toPath())) {
                String[] p = l.split("\t", 2);
                if (p.length < 2 || !p[0].matches("[A-Za-z0-9._-]+")) continue;
                App a = new App();
                a.id = p[0]; a.name = p[1];
                a.icon = new File(catalog(c), "icons/" + a.id + ".png");
                list.add(a);
            }
        } catch (Exception ignored) { }
        return list;
    }

    static final int SLOTS = 24;

    /**
     * Icone nel launcher: ogni app del catalogo prende un posto LinuxAppNN (activity-alias spento nel manifest).
     * Nome e icona arrivano da overlay creati al volo dall'app (FabricatedOverlay) su string/linux_app_NN e
     * drawable/linux_fg_NN (il PNG dell'app), validi per tutto il sistema (il launcher li vede): serve
     * CHANGE_OVERLAY_PACKAGES (privilegiato, privapp-permissions-gbos.xml) e il Builder delle transazioni (API
     * nascosta, l'app è in hidden-api-whitelisted-app). Gli overlay "self-targeting" pubblici valgono solo nel
     * processo dell'app. I posti usati si accendono, gli altri si spengono; posto -> app nelle preferenze.
     */
    static synchronized void publish(Context c) {
        ShortcutManager sm = c.getSystemService(ShortcutManager.class);
        if (sm != null) try { sm.removeAllDynamicShortcuts(); } catch (Exception ignored) { }   // versioni precedenti
        List<App> apps = read(c);
        // posti STABILI: ogni app tiene sempre lo stesso LinuxAppNN. Con i posti in ordine di catalogo, a ogni app
        // nuova le altre scalavano: il launcher aggiornava i nomi ma teneva in cache le icone (legate al posto e
        // alla versione del pacchetto, che non cambia) -> nomi e icone sfalsati. Un'app nuova prende un posto libero,
        // se possibile mai usato prima (nessuna icona vecchia in cache).
        android.content.SharedPreferences assign = c.getSharedPreferences("linux_slot_of", 0);
        java.util.Map<Integer, App> bySlot = new java.util.TreeMap<>();
        java.util.Set<String> ids = new java.util.HashSet<>();
        for (App a : apps) ids.add(a.id);
        java.util.Set<String> used = new java.util.HashSet<>(assign.getStringSet("used", new java.util.HashSet<>()));
        android.content.SharedPreferences.Editor ae = assign.edit();
        for (String k : assign.getAll().keySet())
            if (!k.equals("used") && !ids.contains(k)) ae.remove(k);   // app rimossa: posto libero
        List<App> pending = new ArrayList<>();
        for (App a : apps) {
            int s0 = assign.getInt(a.id, 0);
            if (s0 >= 1 && s0 <= SLOTS && !bySlot.containsKey(s0)) bySlot.put(s0, a); else pending.add(a);
        }
        for (App a : pending) {
            int pick = 0;
            for (int i = 1; i <= SLOTS && pick == 0; i++)
                if (!bySlot.containsKey(i) && !used.contains(String.valueOf(i))) pick = i;
            for (int i = 1; i <= SLOTS && pick == 0; i++) if (!bySlot.containsKey(i)) pick = i;
            if (pick == 0) break;                                        // posti finiti
            bySlot.put(pick, a);
            ae.putInt(a.id, pick);
            used.add(String.valueOf(pick));
        }
        ae.putStringSet("used", used).apply();
        // solo se il catalogo è cambiato: ogni nuovo overlay cambia le risorse dell'app e Android riavvia le sue
        // finestre aperte; con publish() in onResume del Terminale questo diventava un ciclo senza fine
        StringBuilder sig = new StringBuilder();
        for (java.util.Map.Entry<Integer, App> e : bySlot.entrySet())
            sig.append(e.getKey()).append('=').append(e.getValue().id).append('|').append(e.getValue().name).append('|')
               .append(e.getValue().icon.lastModified()).append(';');
        android.content.SharedPreferences sp = c.getSharedPreferences("linux_slots", 0);
        boolean win = LinuxWinLink.installed(c);
        if (sig.toString().equals(sp.getString("sig", null)) && overlaysPresent(c, pkgName(c), "linux_", bySlot.size())
                && (!win || overlaysPresent(c, LinuxWinLink.PKG, "linuxwin_", bySlot.size()))) {
            LinuxWinLink.sendCatalog(c);
            return;
        }
        android.content.res.Resources res = c.getResources();
        String pkg = c.getPackageName();
        int user = android.os.Process.myUid() / 100000;
        android.content.SharedPreferences.Editor slots = c.getSharedPreferences("linux_slots", 0).edit().clear();
        java.util.List<android.os.ParcelFileDescriptor> fds = new ArrayList<>();
        try {
            android.content.om.OverlayManager om = c.getSystemService(android.content.om.OverlayManager.class);
            Class<?> bc = Class.forName("android.content.om.OverlayManagerTransaction$Builder");
            Object tx = bc.getConstructor().newInstance();
            java.lang.reflect.Method reg = bc.getMethod("registerFabricatedOverlay", android.content.om.FabricatedOverlay.class);
            java.lang.reflect.Method unreg = bc.getMethod("unregisterFabricatedOverlay", android.content.om.OverlayIdentifier.class);
            Class<?> fbc = Class.forName("android.content.om.FabricatedOverlay$Builder");
            java.lang.reflect.Method en = bc.getMethod("setEnabled", android.content.om.OverlayIdentifier.class, boolean.class, int.class);
            java.util.Set<String> keep = new java.util.HashSet<>();
            for (int i : bySlot.keySet()) keep.add(String.format(java.util.Locale.ROOT, "linux_%02d", i));
            for (android.content.om.OverlayInfo oi : om.getOverlayInfosForTarget(pkg)) {
                String on = oi.getOverlayName();
                if (on != null && on.startsWith("linux_") && !keep.contains(on)) unreg.invoke(tx, oi.getOverlayIdentifier());
            }
            // stessi nomi e icone per i posti LinuxWinNN dell'app delle finestre (barra del titolo e delle applicazioni)
            if (win) for (android.content.om.OverlayInfo oi : om.getOverlayInfosForTarget(LinuxWinLink.PKG)) {
                String on = oi.getOverlayName();
                if (on != null && on.startsWith("linuxwin_") && !keep.contains(on.replace("linuxwin_", "linux_")))
                    unreg.invoke(tx, oi.getOverlayIdentifier());
            }
            for (java.util.Map.Entry<Integer, App> e : bySlot.entrySet()) {
                int i = e.getKey();
                App a = e.getValue();
                String nn = String.format(java.util.Locale.ROOT, "%02d", i);
                // Builder nascosto: il costruttore pubblico lascia vuoto il pacchetto proprietario (solo self-targeting)
                Object fb = fbc.getConstructor(String.class, String.class, String.class).newInstance(pkg, "linux_" + nn, pkg);
                fbc.getMethod("setTargetOverlayable", String.class).invoke(fb, "LinuxApps");
                // nomi delle risorse con il pacchetto delle risorse (com.gbos.penstatus, non quello dell'app)
                fbc.getMethod("setResourceValue", String.class, int.class, String.class, String.class).invoke(fb,
                        res.getResourceName(R.string.linux_app_01).replace("_01", "_" + nn),
                        android.util.TypedValue.TYPE_STRING, a.name, null);
                // icona: copia di gbos-linux in /data/gbos-linux/icons con l'etichetta SELinux degli APK
                // (apk_data_file): idmap2d legge solo file di quel tipo (non quelli dell'app, della memoria
                // esterna o memfd)
                File sysIcon = new File("/data/gbos-linux/icons/" + a.id + ".png");
                if (sysIcon.isFile()) {
                    android.os.ParcelFileDescriptor fd = android.os.ParcelFileDescriptor.open(sysIcon,
                            android.os.ParcelFileDescriptor.MODE_READ_ONLY);
                    fds.add(fd);
                    fbc.getMethod("setResourceValue", String.class, android.os.ParcelFileDescriptor.class, String.class)
                            .invoke(fb, res.getResourceName(R.drawable.linux_fg_01).replace("_01", "_" + nn), fd, null);
                }
                android.content.om.FabricatedOverlay fo = (android.content.om.FabricatedOverlay) fbc.getMethod("build").invoke(fb);
                reg.invoke(tx, fo);
                en.invoke(tx, fo.getIdentifier(), true, user);
                if (win) {
                    Object wb = fbc.getConstructor(String.class, String.class, String.class)
                            .newInstance(pkg, "linuxwin_" + nn, LinuxWinLink.PKG);
                    fbc.getMethod("setTargetOverlayable", String.class).invoke(wb, "LinuxApps");
                    fbc.getMethod("setResourceValue", String.class, int.class, String.class, String.class).invoke(wb,
                            LinuxWinLink.PKG + ":string/linux_app_" + nn, android.util.TypedValue.TYPE_STRING, a.name, null);
                    if (sysIcon.isFile()) {
                        android.os.ParcelFileDescriptor fd2 = android.os.ParcelFileDescriptor.open(sysIcon,
                                android.os.ParcelFileDescriptor.MODE_READ_ONLY);
                        fds.add(fd2);
                        fbc.getMethod("setResourceValue", String.class, android.os.ParcelFileDescriptor.class, String.class)
                                .invoke(wb, LinuxWinLink.PKG + ":drawable/linux_fg_" + nn, fd2, null);
                    }
                    android.content.om.FabricatedOverlay wo = (android.content.om.FabricatedOverlay) fbc.getMethod("build").invoke(wb);
                    reg.invoke(tx, wo);
                    en.invoke(tx, wo.getIdentifier(), true, user);
                }
                slots.putString(nn, a.id);
            }
            om.commit((android.content.om.OverlayManagerTransaction) bc.getMethod("build").invoke(tx));
        } catch (Throwable e) {
            // senza overlay i posti mostrerebbero solo "Linux": nessun cambiamento (spenti finché non funziona)
            android.util.Log.w("gbos-linux", "overlay delle app Linux", e);
            return;
        } finally {
            for (android.os.ParcelFileDescriptor fd : fds) try { fd.close(); } catch (Exception ignored) { }
        }
        slots.putString("sig", sig.toString());
        slots.apply();
        LinuxWinLink.sendCatalog(c);
        // posti accesi/spenti: il launcher rilegge nomi e icone del pacchetto (spento e riacceso se già acceso)
        android.content.pm.PackageManager pm = c.getPackageManager();
        for (int i = 1; i <= SLOTS; i++) {
            android.content.ComponentName cn = new android.content.ComponentName(pkg,
                    String.format(java.util.Locale.ROOT, "com.gbos.penstatus.LinuxApp%02d", i));
            boolean on = bySlot.containsKey(i);
            int want = on ? android.content.pm.PackageManager.COMPONENT_ENABLED_STATE_ENABLED
                    : android.content.pm.PackageManager.COMPONENT_ENABLED_STATE_DEFAULT;
            try {
                if (on && pm.getComponentEnabledSetting(cn) == want)
                    pm.setComponentEnabledSetting(cn, android.content.pm.PackageManager.COMPONENT_ENABLED_STATE_DEFAULT,
                            android.content.pm.PackageManager.DONT_KILL_APP);
                pm.setComponentEnabledSetting(cn, want, android.content.pm.PackageManager.DONT_KILL_APP);
            } catch (Exception ignored) { }
        }
    }

    /** Id dell'app per il posto LinuxAppNN (assegnato dall'ultimo publish). */
    static String slotApp(Context c, String cls) {
        int i = cls.lastIndexOf("LinuxApp");
        return i < 0 ? null : c.getSharedPreferences("linux_slots", 0).getString(cls.substring(i + 8), null);
    }

    private static final Object REQ_LOCK = new Object();

    /** Richiesta per gbos-ota (file in files/ota). Le richieste allo stesso file sono in fila: la successiva aspetta
     *  che gbos-ota abbia raccolto la precedente (prima due app aperte di seguito: la seconda cancellava la prima,
     *  e su FUSE renameTo non sovrascrive un file esistente). */
    /** GNOME Software (Linux app store) in the catalog of the installed Linux apps. */
    static boolean storeInstalled(Context c) {
        try {
            java.io.File f = new java.io.File(new java.io.File(c.getExternalFilesDir(null), "linux/catalog"), "apps.tsv");
            for (String line : java.nio.file.Files.readAllLines(f.toPath()))
                if (line.startsWith("org.gnome.Software\t")) return true;
        } catch (Exception ignored) { }
        return false;
    }

    /** The system scripts can install the app store after the setup (gbos-ota writes files/ota/linux_features). */
    static boolean systemHasStore(Context c) {
        try {
            String v = new String(java.nio.file.Files.readAllBytes(new java.io.File(
                    new java.io.File(c.getExternalFilesDir(null), "ota"), "linux_features").toPath()), "UTF-8");
            return (" " + v.trim() + " ").contains(" store ");
        } catch (Exception e) { return false; }
    }

    /** Asks gbos-linux to install the app store; the state goes to files/ota/linux_store_status. */
    static boolean installStore(Context c) {
        if (!request(c, "linux_cmd", "store")) return false;
        try (java.io.FileOutputStream o = new java.io.FileOutputStream(new java.io.File(
                new java.io.File(c.getExternalFilesDir(null), "ota"), "linux_store_status"))) {
            o.write("installing".getBytes("UTF-8"));
        } catch (Exception ignored) { }
        return true;
    }

    static boolean request(Context c, String name, String value) {
        synchronized (REQ_LOCK) {
            File dir = new File(c.getExternalFilesDir(null), "ota");
            for (int i = 0; i < 60 && new File(dir, name).exists(); i++) {
                try { Thread.sleep(250); } catch (InterruptedException e) { return false; }
            }
            return write(c, name, value);
        }
    }

    private static boolean write(Context c, String name, String value) {
        try {
            File dir = new File(c.getExternalFilesDir(null), "ota");
            dir.mkdirs();
            File tmp = new File(dir, name + ".tmp");
            try (FileOutputStream o = new FileOutputStream(tmp)) { o.write(value.getBytes("UTF-8")); }
            return tmp.renameTo(new File(dir, name));
        } catch (Exception e) { return false; }
    }

    static String status(Context c) {
        try {
            return new String(Files.readAllBytes(new File(c.getExternalFilesDir(null), "ota/linux_status").toPath()),
                    "UTF-8").trim();
        } catch (Exception e) { return "none"; }
    }

    /** Catalogo rifatto da gbos-linux (installazione, avvio, apt install/remove): scorciatoie aggiornate. */
    public static class Changed extends android.content.BroadcastReceiver {
        @Override
        public void onReceive(Context c, Intent i) { publish(c); }
    }

    /** Toccare l'icona di un'app Linux: avvia tutto e porta la finestra in primo piano (nessuna interfaccia propria). */
    public static class Launcher extends Activity {
        @Override
        protected void onCreate(Bundle b) {
            super.onCreate(b);
            String id = getIntent().getStringExtra("app");
            if (id == null && getIntent().getComponent() != null) id = slotApp(this, getIntent().getComponent().getClassName());
            if (id == null || !id.matches("[A-Za-z0-9._-]+")) { finish(); return; }
            String st = status(this);
            if (st.equals("none") || st.startsWith("error") || st.equals("installing")) {
                // Linux non pronto: si apre il Terminale, che mostra lo stato e l'installazione
                startActivity(new Intent().setClassName(this, "com.gbos.penstatus.LinuxActivity"));
                finish();
                return;
            }
            final Context app = getApplicationContext();
            LinuxWinLink.ensure(app);
            final String appId = id;
            final boolean needStart = !st.equals("running");
            // il trampolino si chiude subito: restando aperto (invisibile) mentre Linux si prepara, i tocchi su altre
            // app Linux riportavano davanti lui invece di aprirle. L'attesa continua nel processo dell'app.
            String label = getTitle() == null ? appId : getTitle().toString();
            android.widget.Toast.makeText(app, "Opening " + label + "\u2026", android.widget.Toast.LENGTH_SHORT).show();
            finish();
            new Thread(() -> {
                if (needStart) request(app, "linux_cmd", "start");
                // aspetta Debian (start), poi display (xkb, ponte X11, gestore finestre) e server X
                for (int i = 0; i < 60 && !status(app).equals("running"); i++) sleep(500);
                request(app, "linux_cmd", "display");
                // finestre separate (app com.gbos.linuxwindows): gbos-wm apre ogni finestra dell'app come finestra Android
                if (LinuxWinLink.installed(app)) {
                    request(app, "linux_cmd", "app:" + appId);   // in fila dopo display (request aspetta)
                    return;
                }
                // ripiego: Termux:X11
                String err = null;
                final boolean fresh = !X11Server.running();   // server X nuovo: la finestra va ricollegata
                for (int i = 0; i < 20; i++) {
                    err = X11Server.start(app);
                    if (!"xkb".equals(err)) break;
                    sleep(1000);
                }
                sleep(1500);   // il gestore finestre si collega al server
                // il comando precedente (display) è già stato raccolto da gbos-ota quando il file non c'è più
                for (int i = 0; i < 20 && new File(app.getExternalFilesDir(null), "ota/linux_cmd").exists(); i++) sleep(250);
                request(app, "linux_cmd", "app:" + appId);
                new Handler(Looper.getMainLooper()).post(() -> {
                    try {
                        app.startActivity(new Intent().setClassName("com.termux.x11", "com.termux.x11.MainActivity")
                                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK | (fresh ? Intent.FLAG_ACTIVITY_CLEAR_TASK : 0)));
                    } catch (Exception e) {
                        android.widget.Toast.makeText(app, "Termux:X11 is not installed", android.widget.Toast.LENGTH_LONG).show();
                    }
                    finish();
                });
            }).start();
        }

        private static void sleep(long ms) { try { Thread.sleep(ms); } catch (InterruptedException ignored) { } }
    }

    /** App del catalogo a cui appartiene una finestra X (classe WM_CLASS o titolo), o null. */
    static App forWindow(Context c, String cls, String title) {
        String k = cls == null ? "" : cls.toLowerCase(java.util.Locale.ROOT);
        for (App a : read(c)) {
            String id = a.id.toLowerCase(java.util.Locale.ROOT);
            if (!k.isEmpty() && (id.equals(k) || id.endsWith("." + k) || id.contains(k) || k.contains(id))) return a;
        }
        for (App a : read(c)) if (title != null && a.name.equalsIgnoreCase(title)) return a;
        return null;
    }

    /** Posto LinuxAppNN dell'app (posti stabili, vedi publish), 0 se non ne ha uno. */
    static int slotOf(Context c, String id) { return c.getSharedPreferences("linux_slot_of", 0).getInt(id, 0); }

    private static String pkgName(Context c) { return c.getPackageName(); }

    /** Gli overlay dei posti esistono ancora? (una reinstallazione dell'app li toglie: i posti tornerebbero "Linux") */
    private static boolean overlaysPresent(Context c, String target, String prefix, int want) {
        try {
            int n = 0;
            for (android.content.om.OverlayInfo oi : c.getSystemService(android.content.om.OverlayManager.class)
                    .getOverlayInfosForTarget(target))
                if (oi.getOverlayName() != null && oi.getOverlayName().startsWith(prefix)) n++;
            return n >= want;
        } catch (Exception e) {
            return false;
        }
    }
}
