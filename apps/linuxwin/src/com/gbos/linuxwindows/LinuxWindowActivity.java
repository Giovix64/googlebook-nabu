package com.gbos.linuxwindows;

import android.app.Activity;
import android.app.ActivityManager;
import android.graphics.Bitmap;
import android.graphics.Canvas;
import android.graphics.Color;
import android.graphics.Paint;
import android.graphics.Rect;
import android.os.Bundle;
import android.text.InputType;
import android.view.KeyEvent;
import android.view.MotionEvent;
import android.view.View;
import android.view.inputmethod.BaseInputConnection;
import android.view.inputmethod.EditorInfo;
import android.view.inputmethod.InputConnection;
import android.view.inputmethod.InputMethodManager;

/**
 * Una finestra di un'app Linux (vedi LinuxWm): task proprio con nome e icona dell'app nella barra, si sposta e si
 * ridimensiona come le app Android. Mostra i pixel della finestra X (scala 1,5 come la densità di Android) e manda a
 * gbos-wm dimensione, tocchi, mouse, rotella, tasti e testo della tastiera.
 */
public class LinuxWindowActivity extends Activity {
    static final float SCALE = 1.5f;
    private LinuxWm.Win win;
    private WinView view;
    private boolean closedByLinux;

    @Override
    protected void onCreate(Bundle b) {
        super.onCreate(b);
        LinuxWm wm = LinuxWm.get();
        win = wm == null ? null : wm.win(getIntent().getIntExtra("id", 0));
        if (win == null || win.gone) { finishAndRemoveTask(); return; }
        win.activity = this;
        getWindow().setBackgroundDrawable(new android.graphics.drawable.ColorDrawable(Color.BLACK));
        view = new WinView();
        // pulsante tastiera (in basso a destra, sopra l'app): apre/chiude la tastiera su schermo
        android.widget.FrameLayout root = new android.widget.FrameLayout(this);
        root.addView(view);
        android.widget.TextView kb = new android.widget.TextView(this);
        kb.setText("\u2328");
        kb.setTextSize(22);
        kb.setTextColor(0xFFE3E3E3);
        kb.setGravity(android.view.Gravity.CENTER);
        android.graphics.drawable.GradientDrawable bg = new android.graphics.drawable.GradientDrawable();
        bg.setShape(android.graphics.drawable.GradientDrawable.OVAL);
        bg.setColor(0xCC2D2F31);
        kb.setBackground(bg);
        kb.setAlpha(0.85f);
        kb.setOnClickListener(v -> toggleKeyboard());
        int sz = Math.round(48 * getResources().getDisplayMetrics().density);
        android.widget.FrameLayout.LayoutParams lp = new android.widget.FrameLayout.LayoutParams(sz, sz,
                android.view.Gravity.BOTTOM | android.view.Gravity.END);
        lp.setMargins(0, 0, sz / 3, sz / 3);
        root.addView(kb, lp);
        setContentView(root);
        view.requestFocus();
        titleChanged();
        // gesto Indietro (predittivo, Android 13+): stesso comportamento
        getOnBackInvokedDispatcher().registerOnBackInvokedCallback(
                android.window.OnBackInvokedDispatcher.PRIORITY_DEFAULT, this::sendEscape);
    }

    @Override
    @SuppressWarnings("deprecation")
    public void onBackPressed() { sendEscape(); }   // "Indietro" = Esc per l'app Linux, non chiude la finestra

    private void sendEscape() {
        LinuxWm wm = LinuxWm.get();
        if (wm != null) { wm.send(LinuxWm.KEY, 0xff1b, 1); wm.send(LinuxWm.KEY, 0xff1b, 0); }
    }

    @Override
    protected void onResume() {
        super.onResume();
        LinuxWm wm = LinuxWm.get();
        if (wm != null && win != null) wm.send(LinuxWm.FOCUS, win.id);
    }

    @Override
    protected void onDestroy() {
        super.onDestroy();
        if (win == null) return;
        if (win.activity == this) win.activity = null;
        // finestra chiusa dall'utente (X della barra del titolo): si chiede all'app Linux di chiudersi
        if (isFinishing() && !win.gone) {
            LinuxWm wm = LinuxWm.get();
            if (wm != null) wm.send(LinuxWm.CLOSE, win.id);
        }
    }

    void damaged(int x, int y, int w, int h) {
        View v = view;
        if (v == null) return;
        v.postInvalidateOnAnimation(Math.round(x * SCALE), Math.round(y * SCALE),
                Math.round((x + w) * SCALE) + 1, Math.round((y + h) * SCALE) + 1);
    }

    /** Nome del task (l'icona è quella del posto LinuxWinNN, data dagli overlay del Device helper). */
    void titleChanged() {
        runOnUiThread(() -> {
            String name = Catalog.nameFor(this, win.cls, win.title);
            String t = name != null ? name : win.title == null || win.title.isEmpty() ? "Linux" : win.title;
            setTaskDescription(new ActivityManager.TaskDescription.Builder().setLabel(t).build());
            setTitle(t);
        });
    }

    // ---------------------------------------------------------------- tasti
    private static int keysym(int code) {
        switch (code) {
            case KeyEvent.KEYCODE_ENTER: case KeyEvent.KEYCODE_NUMPAD_ENTER: return 0xff0d;
            case KeyEvent.KEYCODE_DEL: return 0xff08;
            case KeyEvent.KEYCODE_FORWARD_DEL: return 0xffff;
            case KeyEvent.KEYCODE_TAB: return 0xff09;
            case KeyEvent.KEYCODE_ESCAPE: return 0xff1b;
            case KeyEvent.KEYCODE_DPAD_LEFT: return 0xff51;
            case KeyEvent.KEYCODE_DPAD_UP: return 0xff52;
            case KeyEvent.KEYCODE_DPAD_RIGHT: return 0xff53;
            case KeyEvent.KEYCODE_DPAD_DOWN: return 0xff54;
            case KeyEvent.KEYCODE_MOVE_HOME: return 0xff50;
            case KeyEvent.KEYCODE_MOVE_END: return 0xff57;
            case KeyEvent.KEYCODE_PAGE_UP: return 0xff55;
            case KeyEvent.KEYCODE_PAGE_DOWN: return 0xff56;
            case KeyEvent.KEYCODE_INSERT: return 0xff63;
            case KeyEvent.KEYCODE_SHIFT_LEFT: return 0xffe1;
            case KeyEvent.KEYCODE_SHIFT_RIGHT: return 0xffe2;
            case KeyEvent.KEYCODE_CTRL_LEFT: return 0xffe3;
            case KeyEvent.KEYCODE_CTRL_RIGHT: return 0xffe4;
            case KeyEvent.KEYCODE_ALT_LEFT: return 0xffe9;
            case KeyEvent.KEYCODE_ALT_RIGHT: return 0xfe03;   // AltGr
            case KeyEvent.KEYCODE_META_LEFT: case KeyEvent.KEYCODE_META_RIGHT: return 0xffeb;
            default:
                if (code >= KeyEvent.KEYCODE_F1 && code <= KeyEvent.KEYCODE_F12) return 0xffbe + code - KeyEvent.KEYCODE_F1;
                return 0;
        }
    }

    @Override
    public boolean dispatchKeyEvent(KeyEvent e) {
        LinuxWm wm = LinuxWm.get();
        int code = e.getKeyCode();
        if (wm == null || code == KeyEvent.KEYCODE_BACK || code == KeyEvent.KEYCODE_VOLUME_UP
                || code == KeyEvent.KEYCODE_VOLUME_DOWN || code == KeyEvent.KEYCODE_POWER) return super.dispatchKeyEvent(e);
        boolean down = e.getAction() == KeyEvent.ACTION_DOWN;
        if (e.getAction() == KeyEvent.ACTION_MULTIPLE && e.getCharacters() != null) { wm.text(e.getCharacters()); return true; }
        int ks = keysym(code);
        if (ks != 0) { wm.send(LinuxWm.KEY, ks, down ? 1 : 0); return true; }
        boolean mod = e.isCtrlPressed() || e.isAltPressed() || e.isMetaPressed();
        int ch = e.getUnicodeChar(mod ? 0 : e.getMetaState());
        if (ch <= 0) return super.dispatchKeyEvent(e);
        if (mod) wm.send(LinuxWm.KEY, ch < 0x100 ? ch : 0x01000000 | ch, down ? 1 : 0);   // Ctrl+C ecc.
        else if (down) wm.text(new String(Character.toChars(ch)));
        return true;
    }

    // ---------------------------------------------------------------- vista
    private final class WinView extends View {
        private final Rect src = new Rect(), dst = new Rect();
        private final Paint paint = new Paint(Paint.FILTER_BITMAP_FLAG);
        private int lastW, lastH;

        WinView() {
            super(LinuxWindowActivity.this);
            setFocusable(true);
            setFocusableInTouchMode(true);
        }

        @Override
        protected void onSizeChanged(int w, int h, int ow, int oh) {
            int xw = Math.round(w / SCALE), xh = Math.round(h / SCALE);
            if (xw != lastW || xh != lastH) {
                lastW = xw; lastH = xh;
                LinuxWm wm = LinuxWm.get();
                if (wm != null) wm.send(LinuxWm.RESIZE, win.id, xw, xh);
            }
        }

        @Override
        protected void onDraw(Canvas c) {
            Bitmap b = win.bmp;
            if (b == null) return;
            src.set(0, 0, b.getWidth(), b.getHeight());
            dst.set(0, 0, Math.round(b.getWidth() * SCALE), Math.round(b.getHeight() * SCALE));
            c.drawBitmap(b, src, dst, paint);
        }

        private int x(MotionEvent e) { return Math.max(0, Math.round(e.getX() / SCALE)); }
        private int px(MotionEvent e, int i) { return Math.max(0, Math.round(e.getX(i) / SCALE)); }
        private int py(MotionEvent e, int i) { return Math.max(0, Math.round(e.getY(i) / SCALE)); }
        private int y(MotionEvent e) { return Math.max(0, Math.round(e.getY() / SCALE)); }

        // tocco col dito come su un tablet: tocco breve = clic, dito che scorre = rotella (scorrimento), pressione
        // lunga = tasto destro, pressione lunga e poi trascinamento = trascinamento col tasto sinistro (slider,
        // selezioni). Mouse vero: eventi del mouse così come sono.
        private static final int IDLE = 0, PENDING = 1, SCROLL = 2, DRAG = 3, HELD = 4;
        private int mode, scrollAccX, scrollAccY;
        private float downX, downY, lastX, lastY;
        private final Runnable longPress = () -> {
            if (mode != PENDING) return;
            mode = HELD;   // se il dito si muove ancora: trascinamento; se si alza: tasto destro
            performHapticFeedback(android.view.HapticFeedbackConstants.LONG_PRESS);
        };

        @Override
        public boolean onTouchEvent(MotionEvent e) {
            LinuxWm wm = LinuxWm.get();
            if (wm == null) return false;
            int id = win.id;
            if (e.isFromSource(android.view.InputDevice.SOURCE_MOUSE)) {
                switch (e.getActionMasked()) {
                    case MotionEvent.ACTION_DOWN: requestFocus(); // fallthrough
                    case MotionEvent.ACTION_MOVE: case MotionEvent.ACTION_UP:
                        wm.send(LinuxWm.MOTION, id, x(e), y(e)); break;
                    case MotionEvent.ACTION_BUTTON_PRESS: wm.send(LinuxWm.BUTTON, id, button(e.getActionButton()), 1); break;
                    case MotionEvent.ACTION_BUTTON_RELEASE: wm.send(LinuxWm.BUTTON, id, button(e.getActionButton()), 0); break;
                    default: break;
                }
                return true;
            }
            if (wm.touch && e.getToolType(0) == MotionEvent.TOOL_TYPE_FINGER) {   // real multitouch for the app
                int a = e.getActionMasked(), k = e.getActionIndex();
                switch (a) {
                    case MotionEvent.ACTION_DOWN: requestFocus(); // fallthrough
                    case MotionEvent.ACTION_POINTER_DOWN:
                        wm.send(LinuxWm.TOUCH, id, 0, e.getPointerId(k), px(e, k), py(e, k)); break;
                    case MotionEvent.ACTION_MOVE:
                        for (int p = 0; p < e.getPointerCount(); p++)
                            wm.send(LinuxWm.TOUCH, id, 1, e.getPointerId(p), px(e, p), py(e, p));
                        break;
                    case MotionEvent.ACTION_UP: case MotionEvent.ACTION_POINTER_UP:
                        wm.send(LinuxWm.TOUCH, id, 2, e.getPointerId(k), px(e, k), py(e, k)); break;
                    case MotionEvent.ACTION_CANCEL:
                        for (int p = 0; p < e.getPointerCount(); p++)
                            wm.send(LinuxWm.TOUCH, id, 3, e.getPointerId(p), px(e, p), py(e, p));
                        break;
                    default: break;
                }
                return true;
            }
            float slop = android.view.ViewConfiguration.get(getContext()).getScaledTouchSlop();
            int step = Math.round(36 * getResources().getDisplayMetrics().density);   // un "click" di rotella
            switch (e.getActionMasked()) {
                case MotionEvent.ACTION_DOWN:
                    requestFocus();
                    mode = PENDING; scrollAccX = scrollAccY = 0;
                    downX = lastX = e.getX(); downY = lastY = e.getY();
                    wm.send(LinuxWm.MOTION, id, x(e), y(e));
                    postDelayed(longPress, android.view.ViewConfiguration.getLongPressTimeout());
                    break;
                case MotionEvent.ACTION_MOVE:
                    if (mode == PENDING && Math.hypot(e.getX() - downX, e.getY() - downY) > slop) {
                        removeCallbacks(longPress);
                        mode = SCROLL;
                    } else if (mode == HELD && Math.hypot(e.getX() - downX, e.getY() - downY) > slop) {
                        mode = DRAG;
                        wm.send(LinuxWm.BUTTON, id, 1, 1);
                    }
                    if (mode == SCROLL) {
                        // dito verso l'alto = contenuto verso l'alto = rotella "giù" (come sui telefoni)
                        scrollAccY += Math.round(lastY - e.getY());
                        scrollAccX += Math.round(lastX - e.getX());
                        int dy = scrollAccY / step, dx = scrollAccX / step;
                        if (dy != 0 || dx != 0) {
                            scrollAccY -= dy * step; scrollAccX -= dx * step;
                            wm.send(LinuxWm.SCROLL, id, dx, dy);
                        }
                    } else if (mode == DRAG) wm.send(LinuxWm.MOTION, id, x(e), y(e));
                    lastX = e.getX(); lastY = e.getY();
                    break;
                case MotionEvent.ACTION_UP:
                    removeCallbacks(longPress);
                    if (mode == PENDING) {                                     // tocco breve: clic
                        wm.send(LinuxWm.MOTION, id, x(e), y(e));
                        wm.send(LinuxWm.BUTTON, id, 1, 1); wm.send(LinuxWm.BUTTON, id, 1, 0);
                    } else if (mode == HELD) {                                 // pressione lunga: tasto destro
                        wm.send(LinuxWm.BUTTON, id, 3, 1); wm.send(LinuxWm.BUTTON, id, 3, 0);
                    } else if (mode == DRAG) {
                        wm.send(LinuxWm.MOTION, id, x(e), y(e));
                        wm.send(LinuxWm.BUTTON, id, 1, 0);
                    }
                    mode = IDLE;
                    break;
                case MotionEvent.ACTION_CANCEL:
                    removeCallbacks(longPress);
                    if (mode == DRAG) wm.send(LinuxWm.BUTTON, id, 1, 0);
                    mode = IDLE;
                    break;
                default: break;
            }
            return true;
        }

        private int button(int b) {
            return b == MotionEvent.BUTTON_SECONDARY ? 3 : b == MotionEvent.BUTTON_TERTIARY ? 2 : 1;
        }

        @Override
        public boolean onGenericMotionEvent(MotionEvent e) {
            LinuxWm wm = LinuxWm.get();
            if (wm == null) return false;
            switch (e.getActionMasked()) {
                case MotionEvent.ACTION_HOVER_MOVE:
                    wm.send(LinuxWm.MOTION, win.id, x(e), y(e));
                    return true;
                case MotionEvent.ACTION_SCROLL: {
                    int dy = -Math.round(e.getAxisValue(MotionEvent.AXIS_VSCROLL));
                    int dx = Math.round(e.getAxisValue(MotionEvent.AXIS_HSCROLL));
                    if (dx != 0 || dy != 0) {
                        wm.send(LinuxWm.MOTION, win.id, x(e), y(e));
                        wm.send(LinuxWm.SCROLL, win.id, dx, dy);
                    }
                    return true;
                }
                default: return super.onGenericMotionEvent(e);
            }
        }

        // tastiera su schermo: testo e cancellazioni
        @Override
        public boolean onCheckIsTextEditor() { return true; }

        @Override
        public InputConnection onCreateInputConnection(EditorInfo out) {
            out.inputType = InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_FLAG_NO_SUGGESTIONS;
            out.imeOptions = EditorInfo.IME_FLAG_NO_FULLSCREEN | EditorInfo.IME_FLAG_NO_EXTRACT_UI;
            return new BaseInputConnection(this, false) {
                @Override
                public boolean commitText(CharSequence text, int pos) {
                    LinuxWm wm = LinuxWm.get();
                    if (wm != null && text.length() > 0) wm.text(text.toString());
                    return true;
                }

                @Override
                public boolean deleteSurroundingText(int before, int after) {
                    LinuxWm wm = LinuxWm.get();
                    if (wm != null) for (int i = 0; i < before; i++) {
                        wm.send(LinuxWm.KEY, 0xff08, 1); wm.send(LinuxWm.KEY, 0xff08, 0);
                    }
                    return true;
                }
            };
        }
    }

    private boolean kbShown;

    /** Apre o chiude la tastiera su schermo (pulsante tastiera). */
    void toggleKeyboard() {
        InputMethodManager im = getSystemService(InputMethodManager.class);
        if (im == null || view == null) return;
        android.view.WindowInsets wi = view.getRootWindowInsets();
        kbShown = wi != null && wi.isVisible(android.view.WindowInsets.Type.ime());
        if (kbShown) im.hideSoftInputFromWindow(view.getWindowToken(), 0);
        else { view.requestFocus(); im.showSoftInput(view, 0); }
    }
}
