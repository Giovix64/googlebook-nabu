package com.gbos.penstatus;

import android.content.Context;
import java.io.File;
import java.util.Map;

/**
 * Server X11 per le app grafiche di Debian (Termux:X11, GPL-3.0, app com.termux.x11).
 *
 * Il server gira nel processo dell'app Device helper (stesso utente Android del desktop): il loader di Termux:X11
 * non serve: si esegue con app_process direttamente com.termux.x11.CmdEntryPoint dall'APK di Termux:X11 installato;
 * il server annuncia la sua presenza all'app Termux:X11 dello stesso utente, che lo mostra in una finestra.
 * Socket: astratto "@<files>/x11/.X11-unix/X0"; dentro Debian un ponte (socat, avviato da gbos-linux) lo espone in
 * /tmp/.X11-unix/X0, dove lo cercano le app Linux. Dati della tastiera (xkb): copiati da Debian da gbos-linux nella
 * cartella esterna dell'app (files/x11/xkb).
 */
final class X11Server {
    private static Process proc;

    /** Directory privata (lock, socket): il nome del socket astratto dipende da qui. */
    static File tmpDir(Context c) { return new File(c.getFilesDir(), "x11"); }

    static synchronized boolean running() {
        if (proc == null) return false;
        try { proc.exitValue(); return false; } catch (IllegalThreadStateException e) { return true; }
    }

    static synchronized String start(Context c) {
        if (running()) return null;
        try {
            File tmp = tmpDir(c);
            tmp.mkdirs();
            // APK di Termux:X11 dell'utente Android corrente: il suo CmdEntryPoint è il server. (Il loader ufficiale
            // cerca l'app nell'utente 0 e dall'utente 10 del desktop servirebbe INTERACT_ACROSS_USERS.)
            String apk = c.getPackageManager().getApplicationInfo("com.termux.x11", 0).sourceDir;
            File xkb = new File(c.getExternalFilesDir(null), "x11/xkb");
            if (!new File(xkb, "rules").isDirectory()) return "xkb";
            ProcessBuilder pb = new ProcessBuilder("/system/bin/app_process", "-Xnoimage-dex2oat", "/",
                    "--nice-name=gbos-x11", "com.termux.x11.CmdEntryPoint", ":0", "-ac");
            Map<String, String> env = pb.environment();
            env.put("CLASSPATH", apk);
            env.put("TMPDIR", tmp.getAbsolutePath());
            env.put("XKB_CONFIG_ROOT", xkb.getAbsolutePath());
            pb.redirectErrorStream(true);
            pb.redirectOutput(new File(tmp, "server.log"));
            proc = pb.start();
            return null;
        } catch (Exception e) {
            return e.getMessage();
        }
    }

    static synchronized void stop() {
        if (proc != null) proc.destroy();
        proc = null;
    }
}
