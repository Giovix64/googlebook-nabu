package com.gbos.penstatus;

import android.app.WallpaperManager;
import android.content.Context;
import android.content.SharedPreferences;
import android.content.res.Configuration;
import java.io.InputStream;

/**
 * Default wallpaper "Spark" (Googlebook collection, by BUCK), light/dark like the original adaptive
 * wallpaper. Set on first run; follows the system theme until the user picks another wallpaper.
 */
final class Wallpaper {
    private static final int ASSET_VERSION = 2;   // 2: ritaglio 16:10 + firma "Googlebook / nabu"

    private static SharedPreferences prefs(Context c) {
        return c.getSharedPreferences("wallpaper", Context.MODE_PRIVATE);
    }

    static boolean isDark(Context c) {
        return (c.getResources().getConfiguration().uiMode & Configuration.UI_MODE_NIGHT_MASK)
                == Configuration.UI_MODE_NIGHT_YES;
    }

    /** First run: install Spark and keep following the theme. */
    static void initIfNeeded(Context c) {
        SharedPreferences p = prefs(c);
        if (p.getBoolean("initialized", false)) {
            // immagini aggiornate (versione degli asset): riapplica se Spark è ancora quello in uso
            if (p.getBoolean("auto", false) && p.getInt("ver", 1) < ASSET_VERSION) {
                p.edit().putInt("ver", ASSET_VERSION).apply();
                apply(c, isDark(c));
            }
            return;
        }
        p.edit().putInt("ver", ASSET_VERSION).apply();
        p.edit().putBoolean("initialized", true).putBoolean("auto", true).apply();
        apply(c, isDark(c));
    }

    /** Theme changed: switch variant, unless the user chose a different wallpaper meanwhile. */
    static void onThemeChanged(Context c) {
        SharedPreferences p = prefs(c);
        if (!p.getBoolean("auto", false)) return;
        WallpaperManager wm = WallpaperManager.getInstance(c);
        if (wm.getWallpaperId(WallpaperManager.FLAG_SYSTEM) != p.getInt("id", -1)) {
            p.edit().putBoolean("auto", false).apply();   // the user picked another wallpaper
            return;
        }
        boolean dark = isDark(c);
        if (p.getBoolean("dark", !dark) != dark) apply(c, dark);
    }

    private static void apply(Context c, boolean dark) {
        try (InputStream in = c.getAssets().open(dark ? "spark_dark.jpg" : "spark_light.jpg")) {
            WallpaperManager wm = WallpaperManager.getInstance(c);
            int id = wm.setStream(in, null, true,
                    WallpaperManager.FLAG_SYSTEM | WallpaperManager.FLAG_LOCK);
            prefs(c).edit().putInt("id", wm.getWallpaperId(WallpaperManager.FLAG_SYSTEM))
                    .putBoolean("dark", dark).apply();
        } catch (Exception ignored) { }
    }
}
