package com.gbos.penstatus;

import android.animation.ValueAnimator;
import android.app.Dialog;
import android.content.Context;
import android.content.res.ColorStateList;
import android.graphics.Canvas;
import android.graphics.Color;
import android.graphics.Paint;
import android.graphics.Path;
import android.graphics.PathMeasure;
import android.graphics.Typeface;
import android.graphics.drawable.ColorDrawable;
import android.graphics.drawable.Drawable;
import android.graphics.drawable.GradientDrawable;
import android.graphics.drawable.RippleDrawable;
import android.util.TypedValue;
import android.view.Gravity;
import android.view.View;
import android.view.ViewGroup;
import android.view.Window;
import android.view.animation.LinearInterpolator;
import android.view.animation.OvershootInterpolator;
import android.view.animation.PathInterpolator;
import android.widget.ImageView;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.TextView;

/**
 * Googlebook OS look (Material 3 Expressive, dark) for the Device helper screens: palette, Google Sans Flex with
 * expressive weights, buttons whose corners morph when pressed, shapes that turn and morph (cookie, clover, burst,
 * circle), a wavy progress ring, an expressive switch, grouped lists and spring entrance animations.
 * Everything is drawn in code: the app has no layouts and no AndroidX.
 */
final class Ui {
    // ---------------------------------------------------------------- palette
    static final int BG = 0xFF0E1116, S1 = 0xFF181C22, S2 = 0xFF1F242C, S3 = 0xFF262C35, S4 = 0xFF2F3640,
            OUTLINE = 0xFF3A414C, OUTLINE2 = 0xFF5A6270,
            TEXT = 0xFFE6E8EE, TEXT2 = 0xFFC4CAD4, TEXT3 = 0xFFA9B0BC,
            BLUE = 0xFFA8C7FA, ON_BLUE = 0xFF062E6F, BLUE_C = 0xFF1F3A66, ON_BLUE_C = 0xFFD3E3FD, BLUE_D = 0xFF0E2B52,
            GREEN = 0xFF6DD58C, GREEN_C = 0xFF0F3D22, ON_GREEN_C = 0xFFB8F0C8,
            YELLOW = 0xFFFDD663, YELLOW_C = 0xFF4A3B00, ON_YELLOW_C = 0xFFFFE08A, ON_YELLOW = 0xFF3D2F00,
            CORAL = 0xFFFFB4AB, CORAL_C = 0xFF5C1A14, ON_CORAL_C = 0xFFFFDAD5,
            PURPLE = 0xFFD7BAFF, PURPLE_C = 0xFF2A2140, ON_PURPLE_C = 0xFFEBDDFF;
    /** Tonal families: {container, accent, on container}. */
    static final int[][] TONES = {{BLUE_C, BLUE, ON_BLUE_C}, {GREEN_C, GREEN, ON_GREEN_C},
            {YELLOW_C, YELLOW, ON_YELLOW_C}, {CORAL_C, CORAL, ON_CORAL_C}, {PURPLE_C, PURPLE, ON_PURPLE_C}};
    /** Shapes for ShapeView: {lobes, depth}. 0 lobes = circle. */
    static final float[] COOKIE = {9, .07f}, CLOVER = {4, .2f}, BURST = {12, .1f}, FLOWER = {8, .14f},
            SOFT = {6, .1f}, CIRCLE = {0, 0f};

    static final int FILLED = 0, TONAL = 1, OUTLINED = 2, TEXTB = 3;
    static final PathInterpolator EMPHASIZED = new PathInterpolator(0.2f, 0f, 0f, 1f);

    final Context c;
    private final float d;
    private static Typeface flex;

    Ui(Context c) {
        this.c = c;
        // version for every screen (apps can't read ro.vendor.gbos.version: UpdateChecker reads gbos-ota's file)
        if (UpdateChecker.sContext == null) UpdateChecker.sContext = c.getApplicationContext();
        d = c.getResources().getDisplayMetrics().density;
    }

    int dp(float v) { return Math.round(v * d); }

    /** Google Sans Flex (variable: weight and roundness) if the system has it, else Google Sans. */
    static Typeface flex() {
        if (flex == null) {
            for (String f : new String[] {"/product/fonts/GoogleSansFlex-Regular.ttf", "/system/fonts/GoogleSansFlex-Regular.ttf"}) {
                if (flex == null && new java.io.File(f).canRead()) {
                    try { flex = Typeface.createFromFile(f); } catch (Exception ignored) { }
                }
            }
            if (flex == null) flex = Typeface.create("google-sans", Typeface.NORMAL);
        }
        return flex;
    }

    // ---------------------------------------------------------------- text
    TextView text(CharSequence s, float sp, int color, int weight) {
        TextView t = new TextView(c);
        t.setText(s);
        t.setTextSize(TypedValue.COMPLEX_UNIT_SP, sp);
        t.setTextColor(color);
        weight(t, weight);
        if (sp >= 34) { t.setLetterSpacing(-0.025f); t.setLineSpacing(0, 0.95f); }
        else if (sp <= 18) t.setLineSpacing(0, 1.25f);
        return t;
    }

    static void weight(TextView t, int weight) {
        t.setTypeface(flex());
        t.setFontVariationSettings("'wght' " + weight + ", 'ROND' 100");
    }

    TextView label(CharSequence s) {             // small caps section label
        TextView t = text(s.toString().toUpperCase(), 13, TEXT3, 650);
        t.setLetterSpacing(0.1f);
        return t;
    }

    // ---------------------------------------------------------------- drawables
    /** Rounded rectangle; radii in dp: one value for all corners, or top-left, top-right, bottom-right, bottom-left. */
    GradientDrawable round(int color, float... r) {
        GradientDrawable g = new GradientDrawable();
        g.setColor(color);
        if (r.length == 1) g.setCornerRadius(dp(r[0]));
        else g.setCornerRadii(new float[] {dp(r[0]), dp(r[0]), dp(r[1]), dp(r[1]), dp(r[2]), dp(r[2]), dp(r[3]), dp(r[3])});
        return g;
    }

    Drawable ripple(Drawable content, int rippleColor) {
        return new RippleDrawable(ColorStateList.valueOf(rippleColor), content, null);
    }

    // ---------------------------------------------------------------- buttons
    /** Pill button whose corners square off and that shrinks a little while pressed (shape morph). */
    static class Btn extends TextView {
        private final GradientDrawable shape;
        private final float rest, pressed;
        private ValueAnimator anim;
        float radius;

        Btn(Context c, GradientDrawable shape, float rest) {
            super(c);
            this.shape = shape; this.rest = rest; this.pressed = rest * 0.42f; radius = rest;
        }

        @Override public void setPressed(boolean p) {
            boolean was = isPressed();
            super.setPressed(p);
            if (was == p) return;
            if (anim != null) anim.cancel();
            anim = ValueAnimator.ofFloat(radius, p ? pressed : rest);
            anim.setDuration(p ? 120 : 380);
            anim.setInterpolator(p ? new LinearInterpolator() : new OvershootInterpolator(2.2f));
            anim.addUpdateListener(a -> { radius = (float) a.getAnimatedValue(); shape.setCornerRadius(radius); });
            anim.start();
            animate().scaleX(p ? 0.96f : 1f).scaleY(p ? 0.96f : 1f).setDuration(p ? 120 : 380)
                    .setInterpolator(p ? new LinearInterpolator() : new OvershootInterpolator(2.2f)).start();
        }
    }

    Btn button(CharSequence label, int kind, Runnable action) { return button(label, kind, 56, action); }

    Btn button(CharSequence label, int kind, int heightDp, Runnable action) {
        int fill = kind == FILLED ? BLUE : kind == TONAL ? S3 : Color.TRANSPARENT;
        int fg = kind == FILLED ? ON_BLUE : kind == TEXTB ? BLUE : TEXT;
        GradientDrawable g = new GradientDrawable();
        g.setColor(fill);
        g.setCornerRadius(dp(heightDp / 2f));
        if (kind == OUTLINED) g.setStroke(dp(1.5f), OUTLINE);
        Btn b = new Btn(c, g, dp(heightDp / 2f));
        b.setText(label);
        b.setTextSize(TypedValue.COMPLEX_UNIT_SP, heightDp >= 56 ? 18 : 16);
        b.setTextColor(fg);
        weight(b, kind == FILLED ? 650 : 550);
        b.setGravity(Gravity.CENTER);
        b.setMinHeight(dp(heightDp));
        b.setPadding(dp(kind == TEXTB ? 16 : 28), 0, dp(kind == TEXTB ? 16 : 28), 0);
        b.setBackground(ripple(g, kind == FILLED ? 0x33062E6F : 0x22A8C7FA));
        b.setClickable(true);
        b.setFocusable(true);
        if (action != null) b.setOnClickListener(v -> action.run());
        return b;
    }

    static void restyle(Btn b, int kind) {
        GradientDrawable g = b.shape;
        g.setColor(kind == FILLED ? BLUE : kind == TONAL ? S3 : Color.TRANSPARENT);
        g.setStroke(kind == OUTLINED ? Math.round(1.5f * b.getResources().getDisplayMetrics().density) : 0, OUTLINE);
        b.setTextColor(kind == FILLED ? ON_BLUE : kind == TEXTB ? BLUE : TEXT);
        weight(b, kind == FILLED ? 650 : 550);
    }

    /** Round icon button (e.g. on cards). */
    ImageView iconButton(int icon, int bg, int fg, int sizeDp, Runnable action) {
        ImageView i = new ImageView(c);
        i.setImageResource(icon);
        i.setImageTintList(ColorStateList.valueOf(fg));
        int p = dp(sizeDp * 0.27f);
        i.setPadding(p, p, p, p);
        GradientDrawable g = round(bg, sizeDp * 0.36f);
        i.setBackground(ripple(g, 0x22FFFFFF));
        i.setClickable(true);
        if (action != null) i.setOnClickListener(v -> action.run());
        return i;
    }

    /** Icon on a tonal rounded square. */
    ImageView badge(int icon, int bg, int fg, int sizeDp) {
        ImageView i = new ImageView(c);
        i.setImageResource(icon);
        i.setImageTintList(ColorStateList.valueOf(fg));
        int p = dp(sizeDp * 0.24f);
        i.setPadding(p, p, p, p);
        i.setBackground(round(bg, sizeDp * 0.34f));
        return i;
    }

    /** Small pill badge. */
    TextView chip(CharSequence s, int bg, int fg) {
        TextView t = text(s, 14, fg, 650);
        t.setPadding(dp(12), dp(4), dp(12), dp(5));
        t.setBackground(round(bg, 100));
        return t;
    }

    // ---------------------------------------------------------------- segmented button
    interface Pick { void pick(int i); }

    /** Connected button group: the selected one is filled (blue) with a check, the outer corners stay round. */
    LinearLayout segmented(String[] labels, int selected, Pick pick) { return segmented(labels, selected, pick, false); }

    /** fill: the buttons share the whole width; otherwise each is as wide as its label. */
    LinearLayout segmented(String[] labels, int selected, Pick pick, boolean fill) {
        LinearLayout row = new LinearLayout(c);
        for (int i = 0; i < labels.length; i++) {
            boolean sel = i == selected;
            float outer = 26, inner = 8;
            float l = i == 0 ? outer : inner, r = i == labels.length - 1 ? outer : inner;
            GradientDrawable g = round(sel ? BLUE : S3, l, r, r, l);
            TextView b = text((sel ? "✓  " : "") + labels[i], 17, sel ? ON_BLUE : TEXT2, sel ? 650 : 520);
            b.setGravity(Gravity.CENTER);
            b.setPadding(dp(20), 0, dp(20), 0);
            b.setBackground(ripple(g, 0x22A8C7FA));
            final int idx = i;
            b.setOnClickListener(v -> pick.pick(idx));
            b.setSingleLine(true);
            b.setMinWidth(dp(100));
            LinearLayout.LayoutParams p = fill ? new LinearLayout.LayoutParams(0, dp(52), 1)
                    : new LinearLayout.LayoutParams(-2, dp(52));
            if (i > 0) p.leftMargin = dp(3);
            row.addView(b, p);
        }
        return row;
    }

    // ---------------------------------------------------------------- grouped lists
    /** Group of rows on tonal surfaces: big outer corners, small inner ones, 3 dp apart. */
    LinearLayout group() {
        LinearLayout g = new LinearLayout(c);
        g.setOrientation(LinearLayout.VERTICAL);
        return g;
    }

    /** Re-applies the grouped corners after rows were added (rows that are GONE don't count). */
    void regroup(LinearLayout g) { regroup(g, S1); }

    void regroup(LinearLayout g, int color) {
        java.util.List<View> vis = new java.util.ArrayList<>();
        for (int i = 0; i < g.getChildCount(); i++) if (g.getChildAt(i).getVisibility() != View.GONE) vis.add(g.getChildAt(i));
        for (int i = 0; i < vis.size(); i++) {
            float top = i == 0 ? 28 : 8, bottom = i == vis.size() - 1 ? 28 : 8;
            View v = vis.get(i);
            v.setBackground(ripple(round(color, top, top, bottom, bottom), 0x14FFFFFF));
            LinearLayout.LayoutParams p = (LinearLayout.LayoutParams) v.getLayoutParams();
            p.topMargin = i == 0 ? 0 : dp(3);
            v.setLayoutParams(p);
        }
    }

    /** A row: title + description on the left, an optional widget on the right. */
    LinearLayout row(CharSequence title, CharSequence desc, View end) {
        LinearLayout r = new LinearLayout(c);
        r.setGravity(Gravity.CENTER_VERTICAL);
        r.setPadding(dp(28), dp(20), dp(24), dp(20));
        LinearLayout t = new LinearLayout(c);
        t.setOrientation(LinearLayout.VERTICAL);
        t.addView(text(title, 20, TEXT, 550));
        if (desc != null && desc.length() > 0) {
            TextView ds = text(desc, 16, TEXT3, 420);
            t.addView(ds, top(4));
        }
        r.addView(t, new LinearLayout.LayoutParams(0, -2, 1));
        if (end != null) {
            LinearLayout.LayoutParams p = new LinearLayout.LayoutParams(-2, -2);
            p.leftMargin = dp(20);
            r.addView(end, p);
        }
        r.setLayoutParams(new LinearLayout.LayoutParams(-1, -2));
        return r;
    }

    // ---------------------------------------------------------------- layout helpers
    LinearLayout.LayoutParams top(int topDp) {
        LinearLayout.LayoutParams p = new LinearLayout.LayoutParams(-1, -2);
        p.topMargin = dp(topDp);
        return p;
    }

    LinearLayout.LayoutParams wrapTop(int topDp) {
        LinearLayout.LayoutParams p = new LinearLayout.LayoutParams(-2, -2);
        p.topMargin = dp(topDp);
        return p;
    }

    LinearLayout column() {
        LinearLayout l = new LinearLayout(c);
        l.setOrientation(LinearLayout.VERTICAL);
        return l;
    }

    LinearLayout rowLayout() {
        LinearLayout l = new LinearLayout(c);
        l.setGravity(Gravity.CENTER_VERTICAL);
        return l;
    }

    ScrollView scroll(View v) {
        ScrollView s = new ScrollView(c);
        s.setVerticalScrollBarEnabled(false);
        s.setFillViewport(true);
        s.setOverScrollMode(View.OVER_SCROLL_NEVER);
        s.addView(v);
        return s;
    }

    static void window(android.app.Activity a) {
        a.getWindow().setBackgroundDrawable(new ColorDrawable(BG));
        a.getWindow().setStatusBarColor(BG);
        a.getWindow().setNavigationBarColor(BG);
    }

    // ---------------------------------------------------------------- motion
    /** Spring entrance: from slightly below and transparent. */
    void springIn(View v, int delayMs) {
        v.setAlpha(0f);
        v.setTranslationY(dp(28));
        v.animate().alpha(1f).translationY(0).setStartDelay(delayMs).setDuration(650)
                .setInterpolator(new OvershootInterpolator(1.1f)).start();
    }

    /** Spring entrance for every visible child of a group, one after the other. */
    void stagger(ViewGroup g, int startMs, int stepMs) {
        int n = 0;
        for (int i = 0; i < g.getChildCount(); i++) {
            View v = g.getChildAt(i);
            if (v.getVisibility() == View.VISIBLE) springIn(v, startMs + stepMs * n++);
        }
    }

    // ---------------------------------------------------------------- dialogs
    /** Expressive dialog: big title, text, buttons on the right. Returns the shown dialog. */
    Dialog dialog(CharSequence title, CharSequence msg, CharSequence pos, Runnable onPos, CharSequence neg, Runnable onNeg) {
        Dialog dl = new Dialog(c);
        dl.requestWindowFeature(Window.FEATURE_NO_TITLE);
        LinearLayout box = column();
        box.setPadding(dp(36), dp(32), dp(28), dp(24));
        box.setBackground(round(S2, 36));
        box.addView(text(title, 30, TEXT, 600));
        if (msg != null && msg.length() > 0) box.addView(text(msg, 17, TEXT2, 420), top(14));
        LinearLayout btns = rowLayout();
        btns.setGravity(Gravity.END | Gravity.CENTER_VERTICAL);
        if (neg != null) btns.addView(button(neg, TEXTB, 48, () -> { dl.dismiss(); if (onNeg != null) onNeg.run(); }));
        if (pos != null) {
            LinearLayout.LayoutParams p = new LinearLayout.LayoutParams(-2, -2);
            p.leftMargin = dp(8);
            btns.addView(button(pos, FILLED, 48, () -> { dl.dismiss(); if (onPos != null) onPos.run(); }), p);
        }
        box.addView(btns, top(26));
        dl.setContentView(scroll(box));
        Window w = dl.getWindow();
        if (w != null) {
            w.setBackgroundDrawable(new ColorDrawable(Color.TRANSPARENT));
            w.setLayout(Math.min(dp(620), c.getResources().getDisplayMetrics().widthPixels - dp(32)), -2);
        }
        dl.show();
        box.setScaleX(0.9f); box.setScaleY(0.9f); box.setAlpha(0f);
        box.animate().scaleX(1f).scaleY(1f).alpha(1f).setDuration(420).setInterpolator(new OvershootInterpolator(1.4f)).start();
        return dl;
    }

    // ---------------------------------------------------------------- shapes
    /**
     * Material shape that turns slowly and morphs: polar curve r(t) = 1 - depth + depth * cos(lobes * t).
     * Two shapes with any lobe count morph by blending their radius curves; the colour blends too.
     */
    static class ShapeView extends View {
        private final Paint paint = new Paint(Paint.ANTI_ALIAS_FLAG);
        private final Path path = new Path();
        private float lobes, depth, fromLobes, fromDepth, toLobes, toDepth, t = 1f, angle, speed;
        private int color, fromColor, toColor;
        private ValueAnimator spin, morph;

        ShapeView(Context c, float[] shape, int color, float degPerSec) {
            super(c);
            lobes = toLobes = shape[0]; depth = toDepth = shape[1];
            this.color = toColor = color;
            speed = degPerSec;
        }

        void morphTo(float[] shape, int newColor) {
            fromLobes = lobes; fromDepth = depth; fromColor = color;
            toLobes = shape[0]; toDepth = shape[1]; toColor = newColor;
            if (morph != null) morph.cancel();
            morph = ValueAnimator.ofFloat(0f, 1f);
            morph.setDuration(900);
            morph.setInterpolator(new OvershootInterpolator(1.2f));
            morph.addUpdateListener(a -> { t = (float) a.getAnimatedValue(); invalidate(); });
            t = 0f;
            morph.start();
        }

        @Override protected void onAttachedToWindow() {
            super.onAttachedToWindow();
            if (speed == 0) return;
            spin = ValueAnimator.ofFloat(0f, 360f);
            spin.setDuration((long) (360f / Math.abs(speed) * 1000));
            spin.setRepeatCount(ValueAnimator.INFINITE);
            spin.setInterpolator(new LinearInterpolator());
            spin.addUpdateListener(a -> { angle = (float) a.getAnimatedValue() * Math.signum(speed); invalidate(); });
            spin.start();
        }

        @Override protected void onDetachedFromWindow() {
            super.onDetachedFromWindow();
            if (spin != null) spin.cancel();
            if (morph != null) morph.cancel();
        }

        private static float radius(float lobes, float depth, double th) {
            return lobes == 0 ? 1f : (float) (1 - depth + depth * Math.cos(lobes * th));
        }

        @Override protected void onDraw(Canvas cv) {
            float w = getWidth(), h = getHeight(), R = Math.min(w, h) / 2f, cx = w / 2f, cy = h / 2f;
            float k = Math.max(0f, Math.min(1.08f, t));
            color = t >= 1f ? toColor : blend(fromColor, toColor, Math.min(1f, k));
            paint.setColor(color);
            path.reset();
            int n = 180;
            double rot = Math.toRadians(angle);
            for (int i = 0; i <= n; i++) {
                double th = 2 * Math.PI * i / n;
                float r = t >= 1f ? radius(toLobes, toDepth, th)
                        : radius(fromLobes, fromDepth, th) * (1 - k) + radius(toLobes, toDepth, th) * k;
                float x = cx + (float) (R * r * Math.cos(th + rot)), y = cy + (float) (R * r * Math.sin(th + rot));
                if (i == 0) path.moveTo(x, y); else path.lineTo(x, y);
            }
            path.close();
            cv.drawPath(path, paint);
            if (t >= 1f) { lobes = toLobes; depth = toDepth; }
        }
    }

    static int blend(int a, int b, float f) {
        int ar = (a >> 16) & 255, ag = (a >> 8) & 255, ab = a & 255, br = (b >> 16) & 255, bg = (b >> 8) & 255, bb = b & 255;
        return 0xFF000000 | Math.round(ar + (br - ar) * f) << 16 | Math.round(ag + (bg - ag) * f) << 8 | Math.round(ab + (bb - ab) * f);
    }

    // ---------------------------------------------------------------- wavy progress ring
    /** Circular progress with a gentle wave (Material 3 Expressive); indeterminate = a turning wavy arc. */
    static class WavyRing extends View {
        private final Paint track = new Paint(Paint.ANTI_ALIAS_FLAG), bar = new Paint(Paint.ANTI_ALIAS_FLAG);
        private final Path wave = new Path(), part = new Path();
        private final PathMeasure pm = new PathMeasure();
        private float progress, shown, phase;
        private boolean indeterminate;
        private ValueAnimator clock, ease;

        WavyRing(Context c, float strokeDp) {
            super(c);
            float s = strokeDp * c.getResources().getDisplayMetrics().density;
            for (Paint p : new Paint[] {track, bar}) {
                p.setStyle(Paint.Style.STROKE); p.setStrokeWidth(s); p.setStrokeCap(Paint.Cap.ROUND);
            }
            track.setColor(S3);
            bar.setColor(BLUE);
        }

        void setColors(int trackColor, int barColor) { track.setColor(trackColor); bar.setColor(barColor); invalidate(); }

        /** Without an exact size (e.g. wrap_content in a row) it is as big as its minimum size, never the whole parent. */
        @Override protected void onMeasure(int w, int h) {
            int mw = getSuggestedMinimumWidth(), mh = getSuggestedMinimumHeight();
            if (mw == 0) mw = Math.round(48 * getResources().getDisplayMetrics().density);
            if (mh == 0) mh = mw;
            setMeasuredDimension(MeasureSpec.getMode(w) == MeasureSpec.EXACTLY ? MeasureSpec.getSize(w) : mw,
                    MeasureSpec.getMode(h) == MeasureSpec.EXACTLY ? MeasureSpec.getSize(h) : mh);
        }

        void setIndeterminate(boolean on) { indeterminate = on; invalidate(); }

        void setProgress(float p) {
            progress = Math.max(0f, Math.min(1f, p));
            if (ease != null) ease.cancel();
            ease = ValueAnimator.ofFloat(shown, progress);
            ease.setDuration(700);
            ease.setInterpolator(EMPHASIZED);
            ease.addUpdateListener(a -> { shown = (float) a.getAnimatedValue(); invalidate(); });
            ease.start();
        }

        @Override protected void onAttachedToWindow() {
            super.onAttachedToWindow();
            clock = ValueAnimator.ofFloat(0f, 1f);
            clock.setDuration(6000);
            clock.setRepeatCount(ValueAnimator.INFINITE);
            clock.setInterpolator(new LinearInterpolator());
            clock.addUpdateListener(a -> { phase = (float) a.getAnimatedValue(); invalidate(); });
            clock.start();
        }

        @Override protected void onDetachedFromWindow() { super.onDetachedFromWindow(); if (clock != null) clock.cancel(); }

        @Override protected void onDraw(Canvas cv) {
            float w = getWidth(), h = getHeight(), cx = w / 2f, cy = h / 2f;
            float R = Math.min(w, h) / 2f - bar.getStrokeWidth() * 1.6f, amp = bar.getStrokeWidth() * 0.45f;
            wave.reset();
            int n = 360;
            for (int i = 0; i <= n; i++) {
                double th = -Math.PI / 2 + 2 * Math.PI * i / n;
                float r = R + amp * (float) Math.sin(14 * (th + Math.PI / 2) + phase * 2 * Math.PI);
                float x = cx + (float) (r * Math.cos(th)), y = cy + (float) (r * Math.sin(th));
                if (i == 0) wave.moveTo(x, y); else wave.lineTo(x, y);
            }
            cv.drawPath(wave, track);
            pm.setPath(wave, false);
            float len = pm.getLength();
            part.reset();
            if (indeterminate) {
                float start = phase * len * 2 % len, seg = len * 0.28f;
                if (start + seg <= len) pm.getSegment(start, start + seg, part, true);
                else { pm.getSegment(start, len, part, true); pm.getSegment(0, start + seg - len, part, true); }
            } else if (shown > 0.002f) {
                pm.getSegment(0, len * shown, part, true);
            }
            cv.drawPath(part, bar);
        }
    }

    // ---------------------------------------------------------------- switch
    interface Toggle { boolean set(boolean on); }

    /** Expressive switch: the knob grows and shows a check when on; springy. */
    static class XSwitch extends View {
        private final Paint p = new Paint(Paint.ANTI_ALIAS_FLAG);
        private final Path check = new Path();
        private boolean on;
        private float pos;          // 0 off .. 1 on
        private Toggle listener;
        private ValueAnimator anim;
        private final float dn;

        XSwitch(Context c, boolean on, Toggle l) {
            super(c);
            this.on = on; pos = on ? 1f : 0f; listener = l;
            dn = c.getResources().getDisplayMetrics().density;
            setClickable(true);
            setFocusable(true);
            setOnClickListener(v -> toggle());
            setMinimumWidth(Math.round(64 * dn));
            setMinimumHeight(Math.round(40 * dn));
            setContentDescription("switch");
        }

        boolean isOn() { return on; }

        void toggle() {
            boolean want = !on;
            if (listener != null && !listener.set(want)) return;
            set(want, true);
        }

        void set(boolean v, boolean animate) {
            on = v;
            if (anim != null) anim.cancel();
            if (!animate) { pos = v ? 1f : 0f; invalidate(); return; }
            anim = ValueAnimator.ofFloat(pos, v ? 1f : 0f);
            anim.setDuration(420);
            anim.setInterpolator(new OvershootInterpolator(1.6f));
            anim.addUpdateListener(a -> { pos = (float) a.getAnimatedValue(); invalidate(); });
            anim.start();
        }

        @Override protected void onMeasure(int w, int h) {
            setMeasuredDimension(Math.round(64 * dn), Math.round(40 * dn));
        }

        @Override protected void onDraw(Canvas cv) {
            float w = 64 * dn, h = 38 * dn, top = (getHeight() - h) / 2f, k = Math.max(0f, Math.min(1f, pos));
            p.setStyle(Paint.Style.FILL);
            p.setColor(blend(S3, BLUE, k));
            cv.drawRoundRect(0, top, w, top + h, h / 2, h / 2, p);
            if (k < 0.5f) {
                p.setStyle(Paint.Style.STROKE);
                p.setStrokeWidth(2 * dn);
                p.setColor(OUTLINE2);
                p.setAlpha(Math.round(255 * (1 - k * 2)));
                cv.drawRoundRect(dn, top + dn, w - dn, top + h - dn, h / 2, h / 2, p);
                p.setAlpha(255);
            }
            float r = (9 + 5 * pos) * dn, cx = (19 + 26 * pos) * dn, cy = top + h / 2;
            p.setStyle(Paint.Style.FILL);
            p.setColor(blend(0xFF8E96A3, ON_BLUE, k));
            cv.drawCircle(cx, cy, r, p);
            if (k > 0.6f) {
                p.setStyle(Paint.Style.STROKE);
                p.setStrokeWidth(2.4f * dn);
                p.setStrokeCap(Paint.Cap.ROUND);
                p.setColor(BLUE);
                p.setAlpha(Math.round(255 * Math.min(1f, (k - 0.6f) / 0.4f)));
                check.reset();
                check.moveTo(cx - 5 * dn, cy + 0.5f * dn);
                check.lineTo(cx - 1.5f * dn, cy + 4 * dn);
                check.lineTo(cx + 5.5f * dn, cy - 3.5f * dn);
                cv.drawPath(check, p);
                p.setAlpha(255);
            }
        }
    }

    XSwitch xswitch(boolean on, Toggle l) { return new XSwitch(c, on, l); }

    // ---------------------------------------------------------------- slider
    interface Slide { void slide(int value, boolean done); }

    /** Expressive slider: thick rounded track split by a tall handle bar. */
    static class XSlider extends View {
        private final Paint p = new Paint(Paint.ANTI_ALIAS_FLAG);
        private final int min, max, step;
        private int value;
        private float handleW = 4, grab = 1f;
        private final float dn;
        private Slide listener;

        XSlider(Context c, int min, int max, int step, int value, Slide l) {
            super(c);
            this.min = min; this.max = max; this.step = step; this.value = value; listener = l;
            dn = c.getResources().getDisplayMetrics().density;
            setMinimumHeight(Math.round(48 * dn));
        }

        int value() { return value; }

        void setValue(int v) { value = Math.max(min, Math.min(max, v)); invalidate(); }

        @Override protected void onMeasure(int w, int h) {
            setMeasuredDimension(MeasureSpec.getSize(w), Math.round(48 * dn));
        }

        @Override public boolean onTouchEvent(android.view.MotionEvent e) {
            float pad = 4 * dn, f = (e.getX() - pad) / (getWidth() - 2 * pad);
            int v = min + Math.round(Math.max(0, Math.min(1, f)) * (max - min) / step) * step;
            switch (e.getAction()) {
                case android.view.MotionEvent.ACTION_DOWN:
                    getParent().requestDisallowInterceptTouchEvent(true);
                    animateGrab(0.5f);
                    // fall through
                case android.view.MotionEvent.ACTION_MOVE:
                    if (v != value) { value = v; if (listener != null) listener.slide(v, false); invalidate(); }
                    return true;
                case android.view.MotionEvent.ACTION_UP:
                case android.view.MotionEvent.ACTION_CANCEL:
                    animateGrab(1f);
                    if (listener != null) listener.slide(value, true);
                    return true;
            }
            return super.onTouchEvent(e);
        }

        private void animateGrab(float to) {
            ValueAnimator a = ValueAnimator.ofFloat(grab, to);
            a.setDuration(200);
            a.addUpdateListener(x -> { grab = (float) x.getAnimatedValue(); invalidate(); });
            a.start();
        }

        @Override protected void onDraw(Canvas cv) {
            float w = getWidth(), h = getHeight(), cy = h / 2f, th = 16 * dn, pad = 4 * dn;
            float x = pad + (w - 2 * pad) * (value - min) / (float) (max - min);
            float gap = 6 * dn, hw = handleW * dn * grab;
            p.setColor(BLUE);
            if (x - gap - pad > 0) cv.drawRoundRect(pad, cy - th / 2, x - gap, cy + th / 2, th / 2, th / 2, p);
            p.setColor(S4);
            if (w - pad - x - gap > 0) cv.drawRoundRect(x + gap, cy - th / 2, w - pad, cy + th / 2, th / 2, th / 2, p);
            p.setColor(BLUE);
            cv.drawRoundRect(x - hw / 2, cy - 22 * dn, x + hw / 2, cy + 22 * dn, hw / 2, hw / 2, p);
        }
    }

    /** English or Italian text by the device language (the other languages fall back to English). */
    String t(String en, String it) {
        return "it".equals(c.getResources().getConfiguration().getLocales().get(0).getLanguage()) ? it : en;
    }

    /** Row with a switch; tapping the whole row toggles it. */
    LinearLayout switchRow(CharSequence title, CharSequence desc, boolean on, Toggle l) {
        XSwitch s = xswitch(on, l);
        LinearLayout r = row(title, desc, s);
        r.setClickable(true);
        r.setOnClickListener(v -> s.toggle());
        return r;
    }
}
