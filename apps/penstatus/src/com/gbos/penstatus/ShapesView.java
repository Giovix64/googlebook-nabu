package com.gbos.penstatus;

import android.animation.ValueAnimator;
import android.content.Context;
import android.graphics.Canvas;
import android.graphics.Paint;
import android.graphics.Path;
import android.graphics.RectF;
import android.view.View;
import android.view.animation.LinearInterpolator;

/**
 * Setup illustration: three Material shapes (a "cookie" with rounded lobes, a circle and a pill) that slowly turn
 * and float. Each setup step has its own arrangement and colours; changing step morphs smoothly between them.
 */
public class ShapesView extends View {
    /** Per step: {lobes, cookie x, y, size, circle x, y, size, pill x, y, w, angle} (x/y/size in 0..1 of the view). */
    private static final float[][] LAYOUTS = {
        {9, .38f, .40f, .46f, .72f, .30f, .24f, .62f, .74f, .40f, -30},
        {6, .60f, .36f, .40f, .30f, .62f, .30f, .70f, .76f, .32f, 20},
        {12, .44f, .54f, .50f, .74f, .24f, .20f, .30f, .22f, .30f, 60},
        {4, .55f, .45f, .42f, .26f, .28f, .22f, .66f, .80f, .38f, -10},
        {8, .36f, .58f, .40f, .68f, .58f, .30f, .52f, .20f, .36f, 35},
        {5, .62f, .52f, .48f, .30f, .32f, .26f, .28f, .80f, .30f, -45},
        {10, .48f, .44f, .54f, .78f, .74f, .18f, .24f, .70f, .34f, 15},
        {7, .40f, .36f, .44f, .70f, .62f, .28f, .66f, .18f, .30f, -60},
        {14, .50f, .48f, .58f, .24f, .76f, .20f, .78f, .26f, .32f, 0},
    };
    private static final int[][] COLORS = {   // cookie, circle, pill
        {0xFFA8C7FA, 0xFF5A6E93, 0xFFC4C7C5}, {0xFF7FCFFF, 0xFF4A6A8A, 0xFFE3E3E3},
        {0xFFC2E7FF, 0xFF5B6F8E, 0xFFA8C7FA}, {0xFFFFD8E4, 0xFF7D5260, 0xFFA8C7FA},
        {0xFFB4E5C8, 0xFF3F6A55, 0xFFC4C7C5}, {0xFFFFDDB3, 0xFF7A5A2E, 0xFFA8C7FA},
        {0xFFC7BFFF, 0xFF5A4F8E, 0xFFB4E5C8}, {0xFFA8C7FA, 0xFF3E5F90, 0xFFFFD8E4},
        {0xFFA8C7FA, 0xFF5A6E93, 0xFFFFDDB3},
    };
    private final Paint paint = new Paint(Paint.ANTI_ALIAS_FLAG);
    private final Path path = new Path();
    private final float[] cur = LAYOUTS[0].clone(), from = LAYOUTS[0].clone();
    private final int[] curCol = COLORS[0].clone(), fromCol = COLORS[0].clone();
    private int step;
    private float time;
    private final ValueAnimator clock = ValueAnimator.ofFloat(0f, 1f);
    private ValueAnimator morph;

    public ShapesView(Context c) {
        super(c);
        clock.setDuration(60000);
        clock.setRepeatCount(ValueAnimator.INFINITE);
        clock.setInterpolator(new LinearInterpolator());
        clock.addUpdateListener(a -> { time = (float) a.getAnimatedValue(); invalidate(); });
    }

    @Override protected void onAttachedToWindow() { super.onAttachedToWindow(); clock.start(); }
    @Override protected void onDetachedFromWindow() { super.onDetachedFromWindow(); clock.cancel(); if (morph != null) morph.cancel(); }

    /** Morph to the arrangement of step {@code s}. */
    public void setStep(int s) {
        s = Math.floorMod(s, LAYOUTS.length);
        if (s == step && morph == null) return;
        step = s;
        System.arraycopy(cur, 0, from, 0, cur.length);
        System.arraycopy(curCol, 0, fromCol, 0, curCol.length);
        final float[] to = LAYOUTS[s];
        final int[] toCol = COLORS[s];
        if (morph != null) morph.cancel();
        morph = ValueAnimator.ofFloat(0f, 1f).setDuration(900);
        morph.setInterpolator(new android.view.animation.PathInterpolator(0.2f, 0f, 0f, 1f));
        morph.addUpdateListener(a -> {
            float f = (float) a.getAnimatedValue();
            for (int i = 0; i < cur.length; i++) cur[i] = from[i] + (to[i] - from[i]) * f;
            for (int i = 0; i < curCol.length; i++) curCol[i] = blend(fromCol[i], toCol[i], f);
            invalidate();
        });
        morph.start();
    }

    private static int blend(int a, int b, float f) {
        int r = (int) (((a >> 16) & 255) + (((b >> 16) & 255) - ((a >> 16) & 255)) * f);
        int g = (int) (((a >> 8) & 255) + (((b >> 8) & 255) - ((a >> 8) & 255)) * f);
        int bl = (int) ((a & 255) + ((b & 255) - (a & 255)) * f);
        return 0xFF000000 | (r << 16) | (g << 8) | bl;
    }

    @Override
    protected void onDraw(Canvas c) {
        float w = getWidth(), h = getHeight(), m = Math.min(w, h);
        double t = time * Math.PI * 2;
        float bob = (float) Math.sin(t * 6) * m * 0.012f;

        // pill (behind)
        paint.setColor(curCol[2]);
        float pw = cur[9] * m, ph = pw * 0.38f;
        c.save();
        c.translate(cur[7] * w, cur[8] * h - bob);
        c.rotate(cur[10] + (float) Math.sin(t * 2) * 6);
        c.drawRoundRect(new RectF(-pw / 2, -ph / 2, pw / 2, ph / 2), ph / 2, ph / 2, paint);
        c.restore();

        // circle
        paint.setColor(curCol[1]);
        c.drawCircle(cur[4] * w, cur[5] * h + bob, cur[6] * m / 2, paint);

        // cookie: radius modulated by a cosine with "lobes" bumps, slowly turning
        paint.setColor(curCol[0]);
        float cx = cur[1] * w, cy = cur[2] * h + bob * 0.6f, r = cur[3] * m / 2;
        float lobes = cur[0], rot = (float) (t * 3);
        path.reset();
        int n = 180;
        for (int i = 0; i <= n; i++) {
            double a = i * Math.PI * 2 / n;
            double rr = r * (0.9 + 0.1 * Math.cos(lobes * a));
            float x = cx + (float) (rr * Math.cos(a + rot)), y = cy + (float) (rr * Math.sin(a + rot));
            if (i == 0) path.moveTo(x, y); else path.lineTo(x, y);
        }
        path.close();
        c.drawPath(path, paint);
    }
}
