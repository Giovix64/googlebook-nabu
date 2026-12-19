package com.gbos.cast;

import android.app.PendingIntent;
import android.content.Intent;
import android.graphics.drawable.Icon;
import android.service.quicksettings.Tile;
import android.service.quicksettings.TileService;

/** Quick Settings tile: shows where the screen is cast; tap = stop, or open the display list. */
public class CastTile extends TileService implements Cast.Listener {
    private Cast cast;

    @Override public void onStartListening() {
        cast = Cast.get(this);
        cast.listen(this);
        changed();
    }

    @Override public void onStopListening() {
        if (cast != null) cast.unlisten(this);
    }

    @Override public void onClick() {
        Cast c = Cast.get(this);
        if (c.active()) {
            c.stop(getString(R.string.stopped), false);
            return;
        }
        Intent i = new Intent(this, CastActivity.class).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK);
        startActivityAndCollapse(PendingIntent.getActivity(this, 0, i, PendingIntent.FLAG_IMMUTABLE));
    }

    @Override public void changed() {
        Tile t = getQsTile();
        if (t == null || cast == null) return;
        t.setIcon(Icon.createWithResource(this, R.drawable.ic_cast));
        t.setLabel(getString(R.string.app_name));
        boolean on = cast.active();
        t.setState(on ? Tile.STATE_ACTIVE : Tile.STATE_INACTIVE);
        t.setSubtitle(cast.state == Cast.CASTING ? cast.target
                : on ? getString(R.string.tile_connecting) : null);
        t.updateTile();
    }
}
