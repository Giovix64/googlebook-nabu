package com.gbos.penstatus;

import android.graphics.drawable.Icon;
import android.service.quicksettings.Tile;
import android.service.quicksettings.TileService;
import java.io.File;
import java.io.FileOutputStream;

/**
 * Quick settings tile for an on/off option kept in files/ota/<name> ("1"/"0"), the same file the switch in
 * Settings for tablet writes and the vendor services read (gbos-ssc for auto-rotate and auto-brightness).
 */
abstract class FlagTile extends TileService {
    abstract String name();
    abstract String label();
    abstract int icon();

    @Override public void onStartListening() { refresh(); }

    @Override
    public void onClick() {
        write(!isOn());
        refresh();
    }

    private File file() { return new File(new File(getExternalFilesDir(null), "ota"), name()); }

    boolean isOn() {
        try { return new String(java.nio.file.Files.readAllBytes(file().toPath()), "UTF-8").trim().equals("1"); }
        catch (Exception e) { return false; }
    }

    private void write(boolean on) {
        try {
            File dir = file().getParentFile();
            dir.mkdirs();
            File tmp = new File(dir, name() + ".tmp");
            try (FileOutputStream o = new FileOutputStream(tmp)) { o.write((on ? "1" : "0").getBytes("UTF-8")); }
            tmp.renameTo(file());
        } catch (Exception ignored) { }
    }

    private void refresh() {
        Tile t = getQsTile();
        if (t == null) return;
        boolean on = isOn();
        t.setIcon(Icon.createWithResource(this, icon()));
        t.setLabel(label());
        t.setSubtitle(on ? "On" : "Off");
        t.setState(on ? Tile.STATE_ACTIVE : Tile.STATE_INACTIVE);
        t.updateTile();
    }
}
