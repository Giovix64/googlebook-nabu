#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <limits.h>
#include <poll.h>
#include <stddef.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <sys/un.h>
#include <unistd.h>

static int connect_peer(const struct sockaddr_un *addr, socklen_t len, uid_t uid) {
    int fd = socket(AF_UNIX, SOCK_STREAM | SOCK_NONBLOCK | SOCK_CLOEXEC, 0);
    if (fd < 0) return -1;
    int buffer = 7680;
    if (setsockopt(fd, SOL_SOCKET, SO_SNDBUF, &buffer, sizeof(buffer))) {
        close(fd);
        return -1;
    }
    struct ucred peer;
    socklen_t size = sizeof(peer);
    // Local Unix connect can return EAGAIN for a full backlog; retry on the next chunk.
    if (!connect(fd, (const struct sockaddr *)addr, len) &&
        !getsockopt(fd, SOL_SOCKET, SO_PEERCRED, &peer, &size) &&
        size == sizeof(peer) && peer.uid == uid) return fd;
    close(fd);
    return -1;
}

int main(int argc, char **argv) {
    struct sockaddr_un addr = { .sun_family = AF_UNIX };
    if (argc != 4 || !*argv[2] || strlen(argv[2]) >= sizeof(addr.sun_path) - 1) return 2;
    char *end;
    errno = 0;
    unsigned long uid = strtoul(argv[3], &end, 10);
    if (errno || !*argv[3] || *end || uid == 0 || uid >= UINT_MAX) return 2;
    memcpy(addr.sun_path + 1, argv[2], strlen(argv[2]));
    socklen_t len = offsetof(struct sockaddr_un, sun_path) + 1 + strlen(argv[2]);
    int fifo = open(argv[1], O_RDONLY | O_CLOEXEC | O_NOFOLLOW);
    if (fifo < 0) { perror("audio FIFO"); return 1; }

    // Keep PCM frame boundaries on reconnect, even if a FIFO read splits a frame.
    unsigned char pcm[3840];
    size_t used = 0;
    int fd = -1;
    while (1) {
        ssize_t n = read(fifo, pcm + used, sizeof(pcm) - used);
        if (n < 0 && errno == EINTR) continue;
        if (n <= 0) break;
        used += n;
        if (used != sizeof(pcm)) continue;
        used = 0;
        if (fd < 0) fd = connect_peer(&addr, len, (uid_t)uid);
        if (fd < 0) { poll(NULL, 0, 100); continue; }
        // Never queue old PCM behind a stuck player; discard on backpressure.
        if (send(fd, pcm, sizeof(pcm), MSG_NOSIGNAL) != sizeof(pcm)) {
            close(fd);
            fd = -1;
        }
    }
    return 0;
}
