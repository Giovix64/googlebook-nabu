package com.gbos.linuxwindows;

import android.content.Context;
import android.content.SharedPreferences;
import java.util.Locale;

/**
 * App Linux del catalogo (dal Device helper, WmService MSG_CATALOG): id (file .desktop), nome e posto LinuxWinNN
 * (lo stesso posto LinuxAppNN del launcher, con lo stesso nome e la stessa icona).
 */
final class Catalog {
    private Catalog() { }

    static void save(Context c, String[] ids, String[] names, int[] slots) {
        SharedPreferences.Editor e = c.getSharedPreferences("catalog", 0).edit().clear();
        for (int i = 0; i < ids.length; i++) e.putString("name." + ids[i], names[i]).putInt("slot." + ids[i], slots[i]);
        e.putString("ids", String.join("\n", ids)).apply();
    }

    /** id dell'app a cui appartiene una finestra X (classe WM_CLASS o titolo), o null. */
    static String idFor(Context c, String cls, String title) {
        SharedPreferences p = c.getSharedPreferences("catalog", 0);
        String all = p.getString("ids", "");
        if (all.isEmpty()) return null;
        String[] ids = all.split("\n");
        String k = cls == null ? "" : cls.toLowerCase(Locale.ROOT);
        for (String id : ids) {
            String l = id.toLowerCase(Locale.ROOT);
            if (!k.isEmpty() && (l.equals(k) || l.endsWith("." + k) || l.contains(k) || k.contains(l))) return id;
        }
        for (String id : ids) if (title != null && title.equalsIgnoreCase(p.getString("name." + id, ""))) return id;
        return null;
    }

    static int slotFor(Context c, String cls, String title) {
        String id = idFor(c, cls, title);
        return id == null ? 0 : c.getSharedPreferences("catalog", 0).getInt("slot." + id, 0);
    }

    static String nameFor(Context c, String cls, String title) {
        String id = idFor(c, cls, title);
        return id == null ? null : c.getSharedPreferences("catalog", 0).getString("name." + id, null);
    }
}
