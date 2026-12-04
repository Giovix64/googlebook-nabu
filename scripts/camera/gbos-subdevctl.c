// gbos-subdevctl: legge/imposta i controlli V4L2 di un subdev (sensori, motore di messa a fuoco) per le prove.
//   gbos-subdevctl /dev/v4l-subdevN                elenca i controlli (nome, id, min, max, passo, valore)
//   gbos-subdevctl /dev/v4l-subdevN <id> <valore>  imposta un controllo (id esadecimale, es. 0x009e0901)
// Compilazione: aarch64-linux-android34-clang -O2 -o gbos-subdevctl gbos-subdevctl.c
#include <fcntl.h>
#include <linux/videodev2.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <unistd.h>

int main(int argc, char **argv) {
    if (argc < 2) { fprintf(stderr, "uso: %s /dev/v4l-subdevN [id valore]\n", argv[0]); return 2; }
    int fd = open(argv[1], O_RDWR);
    if (fd < 0) { perror(argv[1]); return 1; }
    if (argc == 4) {
        struct v4l2_control c = { .id = (unsigned)strtoul(argv[2], NULL, 0), .value = atoi(argv[3]) };
        if (ioctl(fd, VIDIOC_S_CTRL, &c) < 0) { perror("VIDIOC_S_CTRL"); return 1; }
        if (ioctl(fd, VIDIOC_G_CTRL, &c) == 0) printf("0x%08x = %d\n", c.id, c.value);
        return 0;
    }
    struct v4l2_queryctrl q = { .id = V4L2_CTRL_FLAG_NEXT_CTRL };
    while (ioctl(fd, VIDIOC_QUERYCTRL, &q) == 0) {
        if (!(q.flags & V4L2_CTRL_FLAG_DISABLED) && q.type != V4L2_CTRL_TYPE_CTRL_CLASS) {
            struct v4l2_control c = { .id = q.id };
            int v = ioctl(fd, VIDIOC_G_CTRL, &c) == 0 ? c.value : -1;
            printf("%-32s 0x%08x min %d max %d step %d = %d%s\n", (char *)q.name, q.id, q.minimum, q.maximum, q.step, v,
                   q.flags & V4L2_CTRL_FLAG_READ_ONLY ? " (sola lettura)" : "");
        }
        q.id |= V4L2_CTRL_FLAG_NEXT_CTRL;
    }
    return 0;
}
