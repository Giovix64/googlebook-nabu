package com.gbos.penstatus;

import android.graphics.drawable.Icon;
import android.service.quicksettings.Tile;
import android.service.quicksettings.TileService;

/** Quick settings tile: each tap rotates the screen by 90 degrees. */
public class RotateTile extends TileService {
    @Override public void onStartListening() { refresh(); }

    @Override
    public void onClick() {
        Rotation.next(this);
        refresh();
    }

    private void refresh() {
        Tile t = getQsTile();
        if (t == null) return;
        t.setIcon(Icon.createWithResource(this, R.drawable.ic_rotate));
        t.setLabel("Rotate");
        t.setSubtitle(Settings_canWrite() ? Rotation.name(Rotation.get(this)) : "Permission needed");
        t.setState(Tile.STATE_ACTIVE);
        t.updateTile();
    }

    private boolean Settings_canWrite() { return android.provider.Settings.System.canWrite(this); }
}
