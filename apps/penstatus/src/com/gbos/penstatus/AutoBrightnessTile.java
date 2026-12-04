package com.gbos.penstatus;

/** Quick settings tile: auto-brightness on/off (files/ota/autobrightness, read by gbos-ssc). */
public class AutoBrightnessTile extends FlagTile {
    @Override String name() { return "autobrightness"; }
    @Override String label() { return "Auto-brightness"; }
    @Override int icon() { return R.drawable.ic_brightness_auto; }
}
