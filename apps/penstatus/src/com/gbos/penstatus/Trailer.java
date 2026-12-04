package com.gbos.penstatus;

import android.content.Context;
import android.graphics.Outline;
import android.net.Uri;
import android.view.Gravity;
import android.view.View;
import android.view.ViewOutlineProvider;
import android.widget.FrameLayout;
import android.widget.ImageView;
import android.widget.LinearLayout;
import android.widget.TextView;
import android.widget.VideoView;
import java.io.File;

/**
 * "Googlebook OS on Xiaomi Pad 5" trailer, at the end of the setup and on the welcome back screen: a silent video that
 * plays in a loop inside a rounded card (no audio track, no sound controls). The video ships in the ROM
 * (/system_ext/media/gbos-trailer.mp4); for tests a copy in the app's files folder wins. Without a video: an animated
 * poster with the Material shapes, so the screen never looks empty.
 */
final class Trailer extends FrameLayout {
    static final String[] PATHS = {"/system_ext/media/gbos-trailer.mp4", "/product/media/gbos-trailer.mp4"};

    Trailer(Context c, Ui u, float radiusDp) {
        super(c);
        float r = u.dp(radiusDp);
        setBackground(u.round(Ui.S1, radiusDp));
        setOutlineProvider(new ViewOutlineProvider() {
            @Override public void getOutline(View v, Outline o) { o.setRoundRect(0, 0, v.getWidth(), v.getHeight(), r); }
        });
        setClipToOutline(true);
        File f = find(c);
        if (f != null) {
            VideoView v = new VideoView(c);
            v.setVideoURI(Uri.fromFile(f));
            v.setOnPreparedListener(mp -> {
                mp.setLooping(true);
                mp.setVolume(0f, 0f);   // the trailer is silent
                v.start();
            });
            v.setOnErrorListener((mp, what, extra) -> true);
            addView(v, new LayoutParams(-1, -1, Gravity.CENTER));
        } else {
            addView(new Ui.ShapeView(c, Ui.FLOWER, Ui.BLUE_C, 12), lp(u, 360, Gravity.START | Gravity.TOP, -90, -110));
            addView(new Ui.ShapeView(c, Ui.CIRCLE, Ui.GREEN_C, 0), lp(u, 280, Gravity.END | Gravity.BOTTOM, -60, -70));
            addView(new Ui.ShapeView(c, Ui.BURST, Ui.YELLOW_C, -14), lp(u, 120, Gravity.END | Gravity.TOP, 60, 40));
            LinearLayout mid = u.column();
            mid.setGravity(Gravity.CENTER_HORIZONTAL);
            ImageView play = u.badge(R.drawable.ic_x_play_fill, Ui.BLUE, Ui.ON_BLUE, 104);
            mid.addView(play, new LinearLayout.LayoutParams(u.dp(104), u.dp(104)));
            TextView t = u.text("Googlebook OS · Xiaomi Pad 5", 28, Ui.TEXT, 620);
            t.setGravity(Gravity.CENTER);
            mid.addView(t, u.wrapTop(22));
            play.animate().scaleX(1.06f).scaleY(1.06f).setDuration(1300).withEndAction(new Runnable() {
                boolean up = true;
                @Override public void run() {
                    up = !up;
                    play.animate().scaleX(up ? 1.06f : 1f).scaleY(up ? 1.06f : 1f).setDuration(1300).withEndAction(this).start();
                }
            }).start();
            addView(mid, new LayoutParams(-2, -2, Gravity.CENTER));
        }
    }

    private static LayoutParams lp(Ui u, int size, int gravity, int dx, int dy) {
        LayoutParams p = new LayoutParams(u.dp(size), u.dp(size), gravity);
        if ((gravity & Gravity.END) == Gravity.END) p.rightMargin = u.dp(dx); else p.leftMargin = u.dp(dx);
        if ((gravity & Gravity.BOTTOM) == Gravity.BOTTOM) p.bottomMargin = u.dp(dy); else p.topMargin = u.dp(dy);
        return p;
    }

    static File find(Context c) {
        File test = new File(c.getExternalFilesDir(null), "trailer.mp4");
        if (test.canRead()) return test;
        for (String p : PATHS) { File f = new File(p); if (f.canRead()) return f; }
        return null;
    }
}
