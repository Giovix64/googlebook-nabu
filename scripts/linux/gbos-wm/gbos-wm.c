/*
 * gbos-wm: finestre Linux come finestre Android separate.
 *
 * Gira in Debian (utente droid) su un server X invisibile (Xvfb) e fa da gestore delle finestre:
 *  - ogni finestra principale di un'app riceve una "cella" propria sullo schermo virtuale (griglia COLS x ROWS di
 *    CELL_W x CELL_H): le finestre non si sovrappongono mai, quindi basta leggere i pixel della cella (XGetImage
 *    sulla radice) e i menu/popup dell'app, aperti vicino alla finestra, finiscono nella stessa cella;
 *  - XDamage dice quali zone sono cambiate: si mandano solo quelle (al massimo ~60 volte al secondo);
 *  - dal Device helper arrivano dimensione della finestra Android, tocchi, tasti e testo: si iniettano con XTest.
 *
 * Collegamento: socket Unix astratto "gbos-linux-wm-<uid app>" del Device helper; si accetta solo se dall'altra
 * parte c'è proprio quell'UID Android (SO_PEERCRED), come il ponte audio.
 *
 * Protocollo (little endian): intestazione u32 tipo, u32 lunghezza del resto, poi i dati.
 *   verso Android:  1 NEW   id w h, titolo\0 classe\0      2 GONE id      3 TITLE id titolo\0
 *                   4 FRAME id x y w h + w*h pixel u32 0xAARRGGBB  5 SIZE id w h
 *   da Android:    101 RESIZE id w h   102 MOTION id x y   103 BUTTON id n premuto   104 KEY keysym premuto
 *                  105 TEXT utf8       106 CLOSE id         107 FOCUS id             108 SCROLL id dx dy
 *
 * Uso: gbos-wm <uid app>   (DISPLAY già impostato verso Xvfb)
 */
#define _GNU_SOURCE
#include <X11/Xatom.h>
#include <X11/Xlib.h>
#include <X11/Xutil.h>
#include <X11/XKBlib.h>
#include <X11/extensions/XTest.h>
#include <sys/stat.h>
#include <fcntl.h>
#include <X11/extensions/Xdamage.h>
#include <X11/extensions/Xfixes.h>
#include <errno.h>
#include <limits.h>
#include <stddef.h>
#include <poll.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <sys/un.h>
#include <time.h>
#include <unistd.h>

#define COLS 3
#define ROWS 3
#define CELL_W 2048
#define CELL_H 1280
#define MAXW (COLS * ROWS)

enum { M_NEW = 1, M_GONE, M_TITLE, M_FRAME, M_SIZE, M_CAPS };
enum { M_RESIZE = 101, M_MOTION, M_BUTTON, M_KEY, M_TEXT, M_CLOSE, M_FOCUS, M_SCROLL, M_TOUCH };

struct win {
    Window w;          /* 0 = cella libera */
    int w_, h_;        /* dimensione attuale */
    int dx, dy, dw, dh, dirty;  /* zona da mandare (coordinate della finestra) */
};

static Display *dpy;
static Window root;
static int sock = -1;
static struct win wins[MAXW];
static Atom a_delete, a_protocols, a_netname, a_utf8, a_transient;

/* touch vero: FIFO del touchscreen virtuale (gbos-touchdev, letto da Xorg). Senza: l'app emula il mouse. */
static int touch_fd = -1;
static const char *touch_path(void) { const char *p = getenv("GBOS_TOUCH_FIFO"); return p ? p : "/run/gbos-touch"; }
static int touch_available(void) { struct stat st; return stat(touch_path(), &st) == 0 && S_ISFIFO(st.st_mode); }
static void touch_line(const char *l) {
    if (touch_fd < 0) touch_fd = open(touch_path(), O_WRONLY | O_NONBLOCK | O_CLOEXEC);
    if (touch_fd < 0) return;
    if (write(touch_fd, l, strlen(l)) < 0) { close(touch_fd); touch_fd = -1; }
}
static uid_t app_uid;

static int cell_x(int i) { return (i % COLS) * CELL_W; }
static int cell_y(int i) { return (i / COLS) * CELL_H; }

static int find(Window w) {
    for (int i = 0; i < MAXW; i++)
        if (wins[i].w == w) return i;
    return -1;
}

/* ---------------------------------------------------------------- socket verso il Device helper */
static int sendall(const void *p, size_t n) {
    const char *c = p;
    while (n) {
        ssize_t r = send(sock, c, n, MSG_NOSIGNAL);
        if (r < 0) { if (errno == EINTR) continue; return -1; }
        c += r; n -= (size_t)r;
    }
    return 0;
}

static void msg(uint32_t type, const void *a, uint32_t alen, const void *b, uint32_t blen) {
    if (sock < 0) return;
    uint32_t h[2] = { type, alen + blen };
    if (sendall(h, 8) || (alen && sendall(a, alen)) || (blen && sendall(b, blen))) {
        close(sock); sock = -1;
    }
}

static void connect_app(void) {
    char name[64];
    snprintf(name, sizeof(name), "gbos-linux-wm-%u", (unsigned)app_uid);
    struct sockaddr_un a = { .sun_family = AF_UNIX };
    size_t l = strlen(name);
    memcpy(a.sun_path + 1, name, l);   /* astratto: sun_path[0] = 0 */
    int fd = socket(AF_UNIX, SOCK_STREAM | SOCK_CLOEXEC, 0);
    if (fd < 0) return;
    if (connect(fd, (struct sockaddr *)&a, (socklen_t)(offsetof(struct sockaddr_un, sun_path) + 1 + l)) == 0) {
        struct ucred cr; socklen_t cl = sizeof(cr);
        if (!getsockopt(fd, SOL_SOCKET, SO_PEERCRED, &cr, &cl) && cl == sizeof(cr) && cr.uid == app_uid) {
            sock = fd;
            return;
        }
    }
    close(fd);
}

/* ---------------------------------------------------------------- finestre */
static char *title_of(Window w) {
    Atom t; int f; unsigned long n, after; unsigned char *p = NULL;
    if (XGetWindowProperty(dpy, w, a_netname, 0, 1024, False, a_utf8, &t, &f, &n, &after, &p) == Success && p && n)
        return (char *)p;
    if (p) XFree(p);
    char *s = NULL;
    if (XFetchName(dpy, w, &s) && s) return s;
    return NULL;
}

static void announce(int i) {
    struct win *v = &wins[i];
    char *t = title_of(v->w);
    XClassHint ch = { 0 };
    XGetClassHint(dpy, v->w, &ch);
    const char *ts = t ? t : "", *cs = ch.res_class ? ch.res_class : "";
    uint32_t hd[3] = { (uint32_t)v->w, (uint32_t)v->w_, (uint32_t)v->h_ };
    size_t tl = strlen(ts) + 1, cl = strlen(cs) + 1;
    char *buf = malloc(tl + cl);
    if (buf) {
        memcpy(buf, ts, tl); memcpy(buf + tl, cs, cl);
        msg(M_NEW, hd, sizeof(hd), buf, (uint32_t)(tl + cl));
        free(buf);
    }
    if (t) XFree(t);
    if (ch.res_name) XFree(ch.res_name);
    if (ch.res_class) XFree(ch.res_class);
    v->dx = 0; v->dy = 0; v->dw = v->w_; v->dh = v->h_; v->dirty = 1;
}

static void mark(int i, int x, int y, int w, int h) {
    struct win *v = &wins[i];
    if (x < 0) { w += x; x = 0; }
    if (y < 0) { h += y; y = 0; }
    if (x + w > v->w_) w = v->w_ - x;
    if (y + h > v->h_) h = v->h_ - y;
    if (w <= 0 || h <= 0) return;
    if (!v->dirty) { v->dx = x; v->dy = y; v->dw = w; v->dh = h; v->dirty = 1; return; }
    int x2 = v->dx + v->dw > x + w ? v->dx + v->dw : x + w, y2 = v->dy + v->dh > y + h ? v->dy + v->dh : y + h;
    v->dx = v->dx < x ? v->dx : x; v->dy = v->dy < y ? v->dy : y;
    v->dw = x2 - v->dx; v->dh = y2 - v->dy;
}

static void manage(Window w) {
    if (find(w) >= 0) return;
    XWindowAttributes at;
    if (!XGetWindowAttributes(dpy, w, &at) || at.override_redirect) { XMapWindow(dpy, w); return; }
    int i = find(0);
    if (i < 0) { XMapWindow(dpy, w); return; }   /* celle finite: la finestra resta dove vuole */
    struct win *v = &wins[i];
    v->w = w;
    v->w_ = at.width < CELL_W ? at.width : CELL_W;
    v->h_ = at.height < CELL_H ? at.height : CELL_H;
    if (v->w_ < 64) v->w_ = 64;
    if (v->h_ < 64) v->h_ = 64;
    XSelectInput(dpy, w, PropertyChangeMask | StructureNotifyMask);
    XSetWindowBorderWidth(dpy, w, 0);
    XMoveResizeWindow(dpy, w, cell_x(i), cell_y(i), (unsigned)v->w_, (unsigned)v->h_);
    XMapRaised(dpy, w);
    XSetInputFocus(dpy, w, RevertToPointerRoot, CurrentTime);
    announce(i);
}

static void unmanage(Window w) {
    int i = find(w);
    if (i < 0) return;
    uint32_t id = (uint32_t)w;
    msg(M_GONE, &id, 4, NULL, 0);
    memset(&wins[i], 0, sizeof(wins[i]));
}

static void resize(int i, int w, int h) {
    if (w < 64) w = 64;
    if (h < 64) h = 64;
    if (w > CELL_W) w = CELL_W;
    if (h > CELL_H) h = CELL_H;
    wins[i].w_ = w; wins[i].h_ = h;
    XMoveResizeWindow(dpy, wins[i].w, cell_x(i), cell_y(i), (unsigned)w, (unsigned)h);
    uint32_t m[3] = { (uint32_t)wins[i].w, (uint32_t)w, (uint32_t)h };
    msg(M_SIZE, m, sizeof(m), NULL, 0);
    mark(i, 0, 0, w, h);
}

/* manda le zone cambiate: pixel letti dalla radice (le celle non si sovrappongono) */
static void flush_frames(void) {
    for (int i = 0; i < MAXW; i++) {
        struct win *v = &wins[i];
        if (!v->w || !v->dirty || sock < 0) continue;
        v->dirty = 0;
        XImage *im = XGetImage(dpy, root, cell_x(i) + v->dx, cell_y(i) + v->dy, (unsigned)v->dw, (unsigned)v->dh,
                               AllPlanes, ZPixmap);
        if (!im) continue;
        size_t n = (size_t)v->dw * (size_t)v->dh * 4;
        uint8_t *px = malloc(n);
        if (px) {
            /* pixel 0xAARRGGBB little endian (byte B G R A): Android li legge come int ARGB senza conversioni */
            uint32_t *o = (uint32_t *)px;
            if (im->bits_per_pixel == 32 && im->byte_order == LSBFirst)
                for (int y = 0; y < v->dh; y++) {
                    const uint32_t *row = (const uint32_t *)(im->data + (size_t)y * (size_t)im->bytes_per_line);
                    for (int x = 0; x < v->dw; x++) *o++ = row[x] | 0xff000000u;
                }
            else
                for (int y = 0; y < v->dh; y++)
                    for (int x = 0; x < v->dw; x++) *o++ = (uint32_t)XGetPixel(im, x, y) | 0xff000000u;
            uint32_t hd[5] = { (uint32_t)v->w, (uint32_t)v->dx, (uint32_t)v->dy, (uint32_t)v->dw, (uint32_t)v->dh };
            msg(M_FRAME, hd, sizeof(hd), px, (uint32_t)n);
            free(px);
        }
        XDestroyImage(im);
    }
}

/* ---------------------------------------------------------------- input dal Device helper */
static void key(KeySym ks, int down) {
    KeyCode kc = XKeysymToKeycode(dpy, ks);
    if (!kc) {
        /* tasto che la tastiera X non ha (es. lettere accentate): si usa un codice libero, rimappato al volo */
        int lo, hi;
        XDisplayKeycodes(dpy, &lo, &hi);
        kc = (KeyCode)hi;
        KeySym m[2] = { ks, ks };
        XChangeKeyboardMapping(dpy, kc, 2, m, 1);
        XSync(dpy, False);
    }
    int shift = 0;
    if (down && XkbKeycodeToKeysym(dpy, kc, 0, 0) != ks && XkbKeycodeToKeysym(dpy, kc, 0, 1) == ks) shift = 1;
    KeyCode sh = XKeysymToKeycode(dpy, XK_Shift_L);
    if (shift) XTestFakeKeyEvent(dpy, sh, True, 0);
    XTestFakeKeyEvent(dpy, kc, down ? True : False, 0);
    if (shift) XTestFakeKeyEvent(dpy, sh, False, 0);
}

static void text(const char *s, uint32_t n) {
    for (uint32_t i = 0; i < n;) {
        uint32_t c = (uint8_t)s[i], len = 1;
        if (c >= 0xf0 && i + 3 < n) { c = ((c & 7) << 18) | ((s[i + 1] & 63) << 12) | ((s[i + 2] & 63) << 6) | (s[i + 3] & 63); len = 4; }
        else if (c >= 0xe0 && i + 2 < n) { c = ((c & 15) << 12) | ((s[i + 1] & 63) << 6) | (s[i + 2] & 63); len = 3; }
        else if (c >= 0xc0 && i + 1 < n) { c = ((c & 31) << 6) | (s[i + 1] & 63); len = 2; }
        i += len;
        KeySym ks = c == '\n' ? XK_Return : c == '\t' ? XK_Tab : c == '\b' ? XK_BackSpace :
                    c < 0x100 ? (KeySym)c : (KeySym)(0x01000000 | c);
        key(ks, 1); key(ks, 0);
    }
}

static void handle(uint32_t type, uint8_t *d, uint32_t n) {
    uint32_t *u = (uint32_t *)d;
    int i = n >= 4 ? find((Window)u[0]) : -1;
    if (getenv("GBOS_WM_DEBUG")) fprintf(stderr, "msg %u len %u win %d a=%u b=%u\n", type, n, i, n >= 8 ? u[1] : 0, n >= 12 ? u[2] : 0);
    switch (type) {
    case M_RESIZE: if (i >= 0 && n >= 12) resize(i, (int)u[1], (int)u[2]); break;
    case M_MOTION:
        if (i >= 0 && n >= 12) XTestFakeMotionEvent(dpy, 0, cell_x(i) + (int)u[1], cell_y(i) + (int)u[2], 0);
        break;
    case M_BUTTON:
        if (i >= 0 && n >= 12) {
            if (u[2]) XSetInputFocus(dpy, wins[i].w, RevertToPointerRoot, CurrentTime);
            XTestFakeButtonEvent(dpy, u[1], u[2] ? True : False, 0);
        }
        break;
    case M_SCROLL:
        if (i >= 0 && n >= 12) {
            int dy = (int32_t)u[2], dx = (int32_t)u[1];
            for (; dy > 0; dy--) { XTestFakeButtonEvent(dpy, 5, True, 0); XTestFakeButtonEvent(dpy, 5, False, 0); }
            for (; dy < 0; dy++) { XTestFakeButtonEvent(dpy, 4, True, 0); XTestFakeButtonEvent(dpy, 4, False, 0); }
            for (; dx > 0; dx--) { XTestFakeButtonEvent(dpy, 7, True, 0); XTestFakeButtonEvent(dpy, 7, False, 0); }
            for (; dx < 0; dx++) { XTestFakeButtonEvent(dpy, 6, True, 0); XTestFakeButtonEvent(dpy, 6, False, 0); }
        }
        break;
    case M_TOUCH:   /* win, azione (0 giù, 1 sposta, 2 su, 3 annulla), id dito, x, y nella finestra */
        if (i >= 0 && n >= 20) {
            char l[96];
            int x = cell_x(i) + (int)u[3], y = cell_y(i) + (int)u[4];
            if (u[1] == 0) { XRaiseWindow(dpy, wins[i].w); XSetInputFocus(dpy, wins[i].w, RevertToPointerRoot, CurrentTime); XFlush(dpy); }
            if (u[1] >= 2) snprintf(l, sizeof(l), "u %u\n", u[2]);
            else snprintf(l, sizeof(l), "%c %u %d %d\n", u[1] == 0 ? 'd' : 'm', u[2], x, y);
            touch_line(l);
        }
        break;
    case M_KEY: if (n >= 8) key((KeySym)u[0], (int)u[1]); break;
    case M_TEXT: text((char *)d, n); break;
    case M_FOCUS:
        if (i >= 0) { XRaiseWindow(dpy, wins[i].w); XSetInputFocus(dpy, wins[i].w, RevertToPointerRoot, CurrentTime); }
        break;
    case M_CLOSE:
        if (i >= 0) {
            Atom *pr; int np = 0, polite = 0;
            if (XGetWMProtocols(dpy, wins[i].w, &pr, &np)) {
                for (int k = 0; k < np; k++) if (pr[k] == a_delete) polite = 1;
                XFree(pr);
            }
            if (polite) {
                XEvent e = { .xclient = { .type = ClientMessage, .window = wins[i].w, .message_type = a_protocols,
                                          .format = 32 } };
                e.xclient.data.l[0] = (long)a_delete; e.xclient.data.l[1] = CurrentTime;
                XSendEvent(dpy, wins[i].w, False, NoEventMask, &e);
            } else XKillClient(dpy, wins[i].w);
        }
        break;
    }
    XFlush(dpy);
}

static uint8_t *rbuf; static size_t rlen, rcap;
static void read_sock(void) {
    if (rcap - rlen < 65536) {
        rcap = rcap ? rcap * 2 : 131072;
        uint8_t *nb = realloc(rbuf, rcap);
        if (!nb) { close(sock); sock = -1; return; }
        rbuf = nb;
    }
    ssize_t r = recv(sock, rbuf + rlen, rcap - rlen, 0);
    if (r <= 0) { if (r < 0 && errno == EINTR) return; close(sock); sock = -1; rlen = 0; return; }
    rlen += (size_t)r;
    size_t off = 0;
    while (rlen - off >= 8) {
        uint32_t *h = (uint32_t *)(rbuf + off);
        if (h[1] > (1u << 20)) { close(sock); sock = -1; rlen = 0; return; }
        if (rlen - off < 8 + (size_t)h[1]) break;
        handle(h[0], rbuf + off + 8, h[1]);
        off += 8 + h[1];
    }
    memmove(rbuf, rbuf + off, rlen - off);
    rlen -= off;
}

static int xerr(Display *d, XErrorEvent *e) { (void)d; (void)e; return 0; }   /* finestre sparite nel frattempo */

static long now_ms(void) {
    struct timespec t; clock_gettime(CLOCK_MONOTONIC, &t);
    return t.tv_sec * 1000L + t.tv_nsec / 1000000L;
}

int main(int argc, char **argv) {
    char *end;
    unsigned long u = argc == 2 ? strtoul(argv[1], &end, 10) : 0;
    if (argc != 2 || !*argv[1] || *end || u == 0 || u >= UINT_MAX) { fprintf(stderr, "uso: gbos-wm <uid app>\n"); return 2; }
    app_uid = (uid_t)u;
    if (!(dpy = XOpenDisplay(NULL))) { fprintf(stderr, "gbos-wm: nessun display\n"); return 1; }
    XSetErrorHandler(xerr);
    root = DefaultRootWindow(dpy);
    int ev, er, dev, der, damage_ev, damage_err;
    if (!XTestQueryExtension(dpy, &ev, &er, &dev, &der) || !XDamageQueryExtension(dpy, &damage_ev, &damage_err)) {
        fprintf(stderr, "gbos-wm: servono XTEST e DAMAGE\n"); return 1;
    }
    a_delete = XInternAtom(dpy, "WM_DELETE_WINDOW", False);
    a_protocols = XInternAtom(dpy, "WM_PROTOCOLS", False);
    a_netname = XInternAtom(dpy, "_NET_WM_NAME", False);
    a_utf8 = XInternAtom(dpy, "UTF8_STRING", False);
    a_transient = XInternAtom(dpy, "WM_TRANSIENT_FOR", False);
    XSelectInput(dpy, root, SubstructureRedirectMask | SubstructureNotifyMask);
    XDamageCreate(dpy, root, XDamageReportRawRectangles);
    XSync(dpy, False);

    /* finestre già aperte prima dell'avvio */
    Window r, p, *ch; unsigned nch;
    if (XQueryTree(dpy, root, &r, &p, &ch, &nch)) {
        for (unsigned k = 0; k < nch; k++) {
            XWindowAttributes at;
            if (XGetWindowAttributes(dpy, ch[k], &at) && at.map_state == IsViewable && !at.override_redirect) manage(ch[k]);
        }
        if (ch) XFree(ch);
    }

    long last = 0, retry = 0;
    for (;;) {
        if (sock < 0 && now_ms() - retry > 1000) {
            retry = now_ms();
            connect_app();
            if (sock >= 0) {
                uint32_t caps = touch_available() ? 1 : 0;   /* bit 0: touch vero (M_TOUCH) */
                msg(M_CAPS, &caps, 4, NULL, 0);
                for (int i = 0; i < MAXW; i++) if (wins[i].w) announce(i);
            }
        }
        while (XPending(dpy)) {
            XEvent e; XNextEvent(dpy, &e);
            if (e.type == damage_ev + XDamageNotify) {
                XDamageNotifyEvent *d = (XDamageNotifyEvent *)&e;
                int cx = d->area.x / CELL_W, cy = d->area.y / CELL_H;
                int x2 = (d->area.x + d->area.width - 1) / CELL_W, y2 = (d->area.y + d->area.height - 1) / CELL_H;
                for (int yy = cy; yy <= y2 && yy < ROWS; yy++)
                    for (int xx = cx; xx <= x2 && xx < COLS; xx++) {
                        int i = yy * COLS + xx;
                        if (wins[i].w) mark(i, d->area.x - cell_x(i), d->area.y - cell_y(i), d->area.width, d->area.height);
                    }
                continue;
            }
            switch (e.type) {
            case MapRequest: manage(e.xmaprequest.window); break;
            case ConfigureRequest: {
                XConfigureRequestEvent *c = &e.xconfigurerequest;
                int i = find(c->window);
                if (i >= 0) {   /* la posizione la decidiamo noi; la dimensione la decide la finestra Android */
                    XConfigureEvent ce = { .type = ConfigureNotify, .event = c->window, .window = c->window,
                                           .x = cell_x(i), .y = cell_y(i), .width = wins[i].w_, .height = wins[i].h_ };
                    XSendEvent(dpy, c->window, False, StructureNotifyMask, (XEvent *)&ce);
                } else {
                    XWindowChanges wc = { c->x, c->y, c->width, c->height, c->border_width, c->above, c->detail };
                    XConfigureWindow(dpy, c->window, (unsigned)c->value_mask, &wc);
                }
                break;
            }
            case UnmapNotify: if (e.xunmap.event == root || find(e.xunmap.window) >= 0) unmanage(e.xunmap.window); break;
            case DestroyNotify: unmanage(e.xdestroywindow.window); break;
            case PropertyNotify:
                if (e.xproperty.atom == a_netname || e.xproperty.atom == XA_WM_NAME) {
                    int i = find(e.xproperty.window);
                    char *t = i >= 0 ? title_of(wins[i].w) : NULL;
                    if (t) {
                        uint32_t id = (uint32_t)wins[i].w;
                        msg(M_TITLE, &id, 4, t, (uint32_t)strlen(t) + 1);
                        XFree(t);
                    }
                }
                break;
            }
        }
        long t = now_ms();
        if (t - last >= 16) { flush_frames(); last = t; }
        struct pollfd pf[2] = { { ConnectionNumber(dpy), POLLIN, 0 }, { sock, POLLIN, 0 } };
        poll(pf, sock >= 0 ? 2 : 1, 16);
        if (sock >= 0 && (pf[1].revents & (POLLIN | POLLHUP | POLLERR))) read_sock();
    }
}
