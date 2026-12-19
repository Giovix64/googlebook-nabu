package com.gbos.cast;

import android.app.Activity;
import android.content.Intent;
import android.content.pm.PackageManager;
import android.graphics.Insets;
import android.media.projection.MediaProjectionConfig;
import android.media.projection.MediaProjectionManager;
import android.net.wifi.WifiManager;
import android.net.wifi.p2p.WifiP2pDevice;
import android.os.Bundle;
import android.os.Handler;
import android.os.Looper;
import android.provider.Settings;
import android.view.Gravity;
import android.view.View;
import android.view.WindowInsets;
import android.widget.FrameLayout;
import android.widget.ImageView;
import android.widget.LinearLayout;
import android.widget.TextView;
import java.util.ArrayList;
import java.util.List;
import java.util.Locale;

/** Screen cast: nearby Miracast displays on the right, what is happening on the left (the shape tells the state). */
public class CastActivity extends Activity implements Cast.Listener {
    private static final int REQ_CAPTURE = 1, REQ_PERMS = 2;
    private static final String[] PERMS = {"android.permission.NEARBY_WIFI_DEVICES", "android.permission.POST_NOTIFICATIONS"};

    private Ui u;
    private Cast cast;
    private final Handler h = new Handler(Looper.getMainLooper());
    private Ui.ShapeView shape;
    private Ui.WavyRing ring;
    private ImageView icon;
    private TextView heroTitle, heroText;
    private LinearLayout heroButtons, list;
    private String pendingAddr, pendingName;
    private int lastLook = -1;

    @Override protected void onCreate(Bundle b) {
        super.onCreate(b);
        u = new Ui(this);
        Ui.window(this);
        cast = Cast.get(this);
        setContentView(build());
    }

    @Override protected void onStart() {
        super.onStart();
        cast.listen(this);
        if (hasPerms()) cast.watch(); else requestPermissions(PERMS, REQ_PERMS);
        changed();
        h.post(tick);
    }

    @Override protected void onStop() {
        super.onStop();
        cast.unlisten(this);
        cast.unwatch();
        h.removeCallbacks(tick);
    }

    private boolean hasPerms() {
        return checkSelfPermission(PERMS[0]) == PackageManager.PERMISSION_GRANTED;
    }

    @Override public void onRequestPermissionsResult(int req, String[] p, int[] r) {
        if (req == REQ_PERMS && hasPerms()) cast.watch();
        changed();
    }

    // ------------------------------------------------------------------ layout

    private View build() {
        boolean wide = getResources().getConfiguration().screenWidthDp >= 840;
        LinearLayout root = new LinearLayout(this);
        root.setOrientation(wide ? LinearLayout.HORIZONTAL : LinearLayout.VERTICAL);
        final int pad = u.dp(wide ? 40 : 20);
        root.setOnApplyWindowInsetsListener((v, ins) -> {
            Insets s = ins.getInsets(WindowInsets.Type.systemBars() | WindowInsets.Type.displayCutout());
            v.setPadding(pad + s.left, pad + s.top, pad + s.right, pad + s.bottom);
            return WindowInsets.CONSUMED;
        });

        // left: title and the hero card
        LinearLayout left = u.column();
        TextView title = u.text(getString(R.string.app_name), wide ? 48 : 38, Ui.TEXT, 560);
        left.addView(title);
        left.addView(u.text(getString(R.string.subtitle), 18, Ui.TEXT3, 430), u.top(6));
        LinearLayout hero = u.column();
        hero.setGravity(Gravity.CENTER_HORIZONTAL);
        hero.setPadding(u.dp(28), u.dp(28), u.dp(28), u.dp(32));
        hero.setBackground(u.round(Ui.S1, 44));
        FrameLayout dial = new FrameLayout(this);
        shape = new Ui.ShapeView(this, Ui.COOKIE, Ui.BLUE_C, 10);
        dial.addView(shape, new FrameLayout.LayoutParams(u.dp(190), u.dp(190), Gravity.CENTER));
        ring = new Ui.WavyRing(this, 8);
        ring.setIndeterminate(true);
        dial.addView(ring, new FrameLayout.LayoutParams(u.dp(250), u.dp(250), Gravity.CENTER));
        icon = new ImageView(this);
        icon.setImageResource(R.drawable.ic_cast);
        dial.addView(icon, new FrameLayout.LayoutParams(u.dp(76), u.dp(76), Gravity.CENTER));
        hero.addView(dial, new LinearLayout.LayoutParams(u.dp(260), u.dp(260)));
        heroTitle = u.text("", 30, Ui.TEXT, 620);
        heroTitle.setGravity(Gravity.CENTER);
        hero.addView(heroTitle, u.top(10));
        heroText = u.text("", 17, Ui.TEXT2, 430);
        heroText.setGravity(Gravity.CENTER);
        hero.addView(heroText, u.top(8));
        heroButtons = u.rowLayout();
        heroButtons.setGravity(Gravity.CENTER);
        hero.addView(heroButtons, u.top(22));
        left.addView(hero, u.top(28));

        // right: nearby displays and tips
        LinearLayout right = u.column();
        right.addView(u.label(getString(R.string.nearby)));
        list = u.group();
        right.addView(list, u.top(12));
        right.addView(u.label(getString(R.string.good_to_know)), u.top(32));
        LinearLayout tips = u.group();
        tips.addView(tip(R.drawable.ic_x_volume, Ui.TONES[1], R.string.tip_sound_t, R.string.tip_sound));
        tips.addView(tip(R.drawable.ic_x_lock, Ui.TONES[2], R.string.tip_protected_t, R.string.tip_protected));
        tips.addView(tip(R.drawable.ic_x_system, Ui.TONES[4], R.string.tip_stop_t, R.string.tip_stop));
        u.regroup(tips);
        right.addView(tips, u.top(12));

        if (wide) {
            root.addView(u.scroll(left), new LinearLayout.LayoutParams(0, -1, 1));   // small window: the card scrolls
            LinearLayout.LayoutParams rp = new LinearLayout.LayoutParams(0, -2, 1.1f);
            rp.leftMargin = u.dp(32);
            root.addView(u.scroll(right), rp);
            return root;
        }
        LinearLayout all = u.column();
        all.addView(left);
        all.addView(right, u.top(32));
        root.addView(u.scroll(all), new LinearLayout.LayoutParams(-1, -1));
        u.stagger(all, 0, 60);
        return root;
    }

    private LinearLayout tip(int ic, int[] tone, int t, int d) {
        LinearLayout r = u.row(getString(t), getString(d), null);
        ImageView b = u.badge(ic, tone[0], tone[1], 48);
        LinearLayout.LayoutParams p = new LinearLayout.LayoutParams(u.dp(48), u.dp(48));
        p.rightMargin = u.dp(20);
        r.addView(b, 0, p);
        return r;
    }

    // ------------------------------------------------------------------ state

    private final Runnable tick = new Runnable() {
        @Override public void run() {
            if (cast.state == Cast.CASTING) heroText.setText(castingText());
            h.postDelayed(this, 1000);
        }
    };

    private String castingText() {
        long s = Math.max(0, (System.currentTimeMillis() - cast.castingSinceMs()) / 1000);
        double mbps = s == 0 ? 0 : cast.sentBytes() * 8.0 / s / 1e6;
        String time = s >= 3600 ? String.format(Locale.ROOT, "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60)
                : String.format(Locale.ROOT, "%d:%02d", s / 60, s % 60);
        return cast.detail + "\n" + time + " · " + String.format(Locale.getDefault(), "%.1f Mbit/s", mbps);
    }

    @Override public void changed() {
        if (heroTitle == null) return;
        int look;
        heroButtons.removeAllViews();
        boolean wifiOn = getSystemService(WifiManager.class).isWifiEnabled();
        if (!hasPerms()) {
            look = 5;
            heroTitle.setText(R.string.perm_title);
            heroText.setText(R.string.perm_text);
            heroButtons.addView(u.button(getString(R.string.allow), Ui.FILLED, 52, () -> requestPermissions(PERMS, REQ_PERMS)));
        } else if (!wifiOn && !cast.active()) {
            look = 5;
            heroTitle.setText(R.string.wifi_off_title);
            heroText.setText(R.string.wifi_off_text);
            heroButtons.addView(u.button(getString(R.string.wifi_settings), Ui.FILLED, 52,
                    () -> startActivity(new Intent(Settings.Panel.ACTION_WIFI))));
        } else if (cast.state == Cast.CASTING) {
            look = 3;
            heroTitle.setText(getString(R.string.casting_to, cast.target));
            heroText.setText(castingText());
            heroButtons.addView(u.button(getString(R.string.stop_casting), Ui.FILLED, 52, () -> cast.stop(getString(R.string.stopped), false)));
        } else if (cast.state == Cast.CONNECTING || cast.state == Cast.STARTING) {
            look = 2;
            heroTitle.setText(getString(cast.state == Cast.CONNECTING ? R.string.connecting_to : R.string.starting_on, cast.target));
            heroText.setText(cast.state == Cast.CONNECTING ? R.string.connecting_text : R.string.starting_text);
            heroButtons.addView(u.button(getString(R.string.cancel), Ui.OUTLINED, 52, () -> cast.stop(getString(R.string.stopped), false)));
        } else if (!cast.lastError.isEmpty() && !cast.lastError.equals("perm")) {
            look = 4;
            heroTitle.setText(R.string.couldnt_cast);
            heroText.setText(cast.lastError);
            heroButtons.addView(u.button(getString(R.string.try_again), Ui.TONAL, 52, () -> { cast.lastError = ""; changed(); }));
        } else {
            look = 1;
            heroTitle.setText(R.string.searching_title);
            String w = cast.wfdStatus();
            heroText.setText(w.equals("error") ? getString(R.string.wfd_error) : getString(R.string.searching_text));
        }
        if (look != lastLook) {
            int[][] looks = {null, {Ui.BLUE_C, Ui.BLUE}, {Ui.PURPLE_C, Ui.PURPLE}, {Ui.GREEN_C, Ui.GREEN}, {Ui.CORAL_C, Ui.CORAL}, {Ui.YELLOW_C, Ui.YELLOW}};
            float[][] shapes = {null, Ui.COOKIE, Ui.FLOWER, Ui.SOFT, Ui.CLOVER, Ui.BURST};
            shape.morphTo(shapes[look], looks[look][0]);
            icon.setImageTintList(android.content.res.ColorStateList.valueOf(looks[look][1]));
            ring.setColors(Ui.S3, looks[look][1]);
            ring.setVisibility(look == 1 || look == 2 ? View.VISIBLE : View.INVISIBLE);
            if (lastLook >= 0) { u.springIn(heroTitle, 0); u.springIn(heroText, 60); }
            lastLook = look;
        }
        fillList();
    }

    private void fillList() {
        list.removeAllViews();
        List<WifiP2pDevice> ds;
        synchronized (cast.displays) { ds = new ArrayList<>(cast.displays); }
        if (cast.active() && cast.find(cast.targetAddr()) == null && cast.targetAddr() != null) {
            // the display leaves the peer list once connected: keep showing it
            LinearLayout r = u.row(cast.target, getString(R.string.display_connected), u.badge(R.drawable.ic_cast, Ui.GREEN_C, Ui.GREEN, 48));
            list.addView(r);
        }
        for (WifiP2pDevice d : ds) {
            String name = Cast.name(d);
            boolean isTarget = cast.active() && d.deviceAddress.equals(cast.targetAddr());
            String desc = isTarget ? getString(cast.state == Cast.CASTING ? R.string.display_connected : R.string.display_connecting)
                    : d.status == WifiP2pDevice.UNAVAILABLE ? getString(R.string.display_busy) : getString(R.string.display_ready);
            LinearLayout r = u.row(name, desc, u.badge(R.drawable.ic_cast, isTarget ? Ui.GREEN_C : Ui.BLUE_C,
                    isTarget ? Ui.GREEN : Ui.BLUE, 48));
            if (!cast.active()) {
                r.setClickable(true);
                r.setOnClickListener(v -> start(d.deviceAddress, name));
            }
            list.addView(r);
        }
        if (list.getChildCount() == 0) {
            LinearLayout r = u.row(getString(R.string.no_displays), getString(R.string.no_displays_text), null);
            list.addView(r);
        }
        u.regroup(list);
    }

    // ------------------------------------------------------------------ start

    private void start(String addr, String name) {
        pendingAddr = addr;
        pendingName = name;
        MediaProjectionManager mpm = getSystemService(MediaProjectionManager.class);
        Intent i;
        try { i = mpm.createScreenCaptureIntent(MediaProjectionConfig.createConfigForDefaultDisplay()); }
        catch (Throwable t) { i = mpm.createScreenCaptureIntent(); }
        startActivityForResult(i, REQ_CAPTURE);
    }

    @Override protected void onActivityResult(int req, int res, Intent data) {
        super.onActivityResult(req, res, data);
        if (req != REQ_CAPTURE || res != RESULT_OK || data == null || pendingAddr == null) return;
        startForegroundService(new Intent(this, CastService.class).putExtra("code", res).putExtra("data", data)
                .putExtra("addr", pendingAddr).putExtra("name", pendingName));
    }
}
