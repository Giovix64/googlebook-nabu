package com.gbos.penstatus;

/** Quick settings tile: auto-rotate on/off (files/ota/autorotate, read by gbos-ssc). */
public class AutoRotateTile extends FlagTile {
    @Override String name() { return "autorotate"; }
    @Override String label() { return "Auto-rotate"; }
    @Override int icon() { return R.drawable.ic_rotate; }
}
