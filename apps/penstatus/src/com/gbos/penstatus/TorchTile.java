package com.gbos.penstatus;

import android.graphics.drawable.Icon;
import android.service.quicksettings.Tile;
import android.service.quicksettings.TileService;
import java.io.File;
import java.io.FileOutputStream;

/**
 * Flashlight tile without a camera HAL: writes "1"/"0" to files/torch in the app's external
 * dir; the vendor helper gbos-torch.sh (root) mirrors it to the PM8150L flash LED.
 */
public class TorchTile extends TileService {
    private File flag() { return new File(getExternalFilesDir(null), "torch"); }

    private boolean isOn() {
        return getSharedPreferences("torch", MODE_PRIVATE).getBoolean("on", false);
    }

    @Override public void onStartListening() { refresh(); }

    @Override
    public void onClick() {
        boolean on = !isOn();
        getSharedPreferences("torch", MODE_PRIVATE).edit().putBoolean("on", on).commit();
        try (FileOutputStream o = new FileOutputStream(flag(), false)) {
            o.write((on ? "1" : "0").getBytes());
        } catch (Exception ignored) { }
        refresh();
    }

    private void refresh() {
        Tile t = getQsTile();
        if (t == null) return;
        t.setIcon(Icon.createWithResource(this, R.drawable.ic_torch));
        t.setLabel("Flashlight");
        t.setState(isOn() ? Tile.STATE_ACTIVE : Tile.STATE_INACTIVE);
        t.updateTile();
    }
}
