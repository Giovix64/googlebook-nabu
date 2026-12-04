/*
 * gbos-touchdev: virtual multitouch screen (uinput) for the Linux apps in separate windows.
 *
 * Xvfb has no touch devices, so the Linux windows only got mouse events. Now the X server is Xorg (dummy video
 * driver) and reads this device with the evdev driver, grabbed (GrabDevice): Android's own input stack never sees
 * these touches. gbos-wm (inside Debian, user droid) writes the touches to a FIFO, one per line, in X root
 * coordinates:
 *     d <id> <x> <y>     finger down        m <id> <x> <y>     move        u <id>     finger up
 *
 * Usage: gbos-touchdev <fifo> <width> <height> <node file>
 *   creates the device, writes its char device "major minor" to <node file> (gbos-linux makes the node inside
 *   Debian), then serves the FIFO forever (reopened when the writer goes away).
 * Built static: aarch64-linux-gnu-gcc -static -O2 (like gbos-nsroot).
 */
#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <linux/uinput.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/stat.h>
#include <sys/sysmacros.h>
#include <unistd.h>

#define SLOTS 10

static int ufd;
static int slot_id[SLOTS];   /* id of the finger in each slot, -1 = free */

static void emit(int type, int code, int value) {
    struct input_event e = {0};
    e.type = type; e.code = code; e.value = value;
    if (write(ufd, &e, sizeof(e)) != (ssize_t)sizeof(e)) perror("write");
}

static int slot_of(int id, int alloc) {
    for (int s = 0; s < SLOTS; s++) if (slot_id[s] == id) return s;
    if (!alloc) return -1;
    for (int s = 0; s < SLOTS; s++) if (slot_id[s] < 0) { slot_id[s] = id; return s; }
    return -1;
}

static void sync_touch(void) {
    int any = 0;
    for (int s = 0; s < SLOTS; s++) if (slot_id[s] >= 0) any = 1;
    emit(EV_KEY, BTN_TOUCH, any);
    emit(EV_SYN, SYN_REPORT, 0);
}

static int abs_setup(int code, int max) {
    struct uinput_abs_setup a = {0};
    a.code = code; a.absinfo.minimum = 0; a.absinfo.maximum = max;
    return ioctl(ufd, UI_ABS_SETUP, &a);
}

int main(int argc, char **argv) {
    if (argc != 5) { fprintf(stderr, "uso: gbos-touchdev <fifo> <larghezza> <altezza> <file nodo>\n"); return 2; }
    const char *fifo = argv[1], *nodefile = argv[4];
    int w = atoi(argv[2]), h = atoi(argv[3]);
    for (int s = 0; s < SLOTS; s++) slot_id[s] = -1;

    ufd = open("/dev/uinput", O_WRONLY | O_NONBLOCK);
    if (ufd < 0) { perror("/dev/uinput"); return 1; }
    ioctl(ufd, UI_SET_EVBIT, EV_KEY);
    ioctl(ufd, UI_SET_KEYBIT, BTN_TOUCH);
    ioctl(ufd, UI_SET_EVBIT, EV_ABS);
    ioctl(ufd, UI_SET_ABSBIT, ABS_X);
    ioctl(ufd, UI_SET_ABSBIT, ABS_Y);
    ioctl(ufd, UI_SET_ABSBIT, ABS_MT_SLOT);
    ioctl(ufd, UI_SET_ABSBIT, ABS_MT_TRACKING_ID);
    ioctl(ufd, UI_SET_ABSBIT, ABS_MT_POSITION_X);
    ioctl(ufd, UI_SET_ABSBIT, ABS_MT_POSITION_Y);
    ioctl(ufd, UI_SET_PROPBIT, INPUT_PROP_DIRECT);
    abs_setup(ABS_X, w - 1); abs_setup(ABS_Y, h - 1);
    abs_setup(ABS_MT_POSITION_X, w - 1); abs_setup(ABS_MT_POSITION_Y, h - 1);
    abs_setup(ABS_MT_SLOT, SLOTS - 1); abs_setup(ABS_MT_TRACKING_ID, 65535);
    struct uinput_setup us = {0};
    us.id.bustype = BUS_VIRTUAL; us.id.vendor = 0x6762; us.id.product = 0x7463;   /* "gb" "tc" */
    snprintf(us.name, sizeof(us.name), "gbos-linux-touch");
    if (ioctl(ufd, UI_DEV_SETUP, &us) || ioctl(ufd, UI_DEV_CREATE)) { perror("uinput create"); return 1; }

    /* char device of the event node: /sys/devices/virtual/input/<sysname>/eventN/dev = "major:minor" */
    char sys[64] = {0}, path[256], dev[32] = {0};
    if (ioctl(ufd, UI_GET_SYSNAME(sizeof(sys)), sys) < 0) { perror("sysname"); return 1; }
    for (int tries = 0; tries < 50 && !dev[0]; tries++) {
        for (int n = 0; n < 64 && !dev[0]; n++) {
            snprintf(path, sizeof(path), "/sys/devices/virtual/input/%s/event%d/dev", sys, n);
            FILE *f = fopen(path, "r");
            if (f) { if (!fgets(dev, sizeof(dev), f)) dev[0] = 0; fclose(f); }
        }
        if (!dev[0]) usleep(100000);
    }
    if (!dev[0]) { fprintf(stderr, "nodo eventN non trovato per %s\n", sys); return 1; }
    int maj = 0, min = 0;
    sscanf(dev, "%d:%d", &maj, &min);
    FILE *nf = fopen(nodefile, "w");
    if (!nf) { perror(nodefile); return 1; }
    fprintf(nf, "%d %d\n", maj, min);
    fclose(nf);
    printf("gbos-touchdev: %s, nodo %d:%d\n", sys, maj, min);
    fflush(stdout);

    unlink(fifo);
    if (mkfifo(fifo, 0666) < 0) { perror(fifo); return 1; }
    chmod(fifo, 0666);   /* gbos-wm (user droid) writes to it */
    for (;;) {
        FILE *in = fopen(fifo, "r");   /* blocks until gbos-wm opens it */
        if (!in) { perror(fifo); sleep(1); continue; }
        char line[128];
        while (fgets(line, sizeof(line), in)) {
            char op; int id, x = 0, y = 0;
            if (sscanf(line, "%c %d %d %d", &op, &id, &x, &y) < 2) continue;
            int s = slot_of(id, op == 'd');
            if (s < 0) continue;
            emit(EV_ABS, ABS_MT_SLOT, s);
            if (op == 'u') {
                emit(EV_ABS, ABS_MT_TRACKING_ID, -1);
                slot_id[s] = -1;
            } else {
                if (op == 'd') emit(EV_ABS, ABS_MT_TRACKING_ID, id & 0xffff);
                emit(EV_ABS, ABS_MT_POSITION_X, x);
                emit(EV_ABS, ABS_MT_POSITION_Y, y);
                if (s == 0 || slot_of(id, 0) == 0) { emit(EV_ABS, ABS_X, x); emit(EV_ABS, ABS_Y, y); }
            }
            sync_touch();
        }
        fclose(in);
        /* writer gone (gbos-wm restarted): lift every finger */
        for (int k = 0; k < SLOTS; k++) if (slot_id[k] >= 0) {
            emit(EV_ABS, ABS_MT_SLOT, k); emit(EV_ABS, ABS_MT_TRACKING_ID, -1); slot_id[k] = -1;
        }
        sync_touch();
    }
}
