/*
 * gbos-sysv: memoria condivisa e semafori System V per le app di Debian su Googlebook OS (Xiaomi Pad 5).
 *
 * Il kernel GKI del tablet è senza CONFIG_SYSVIPC: shmget/semget rispondono ENOSYS e le app Qt 5 che usano
 * QSharedMemory/QSystemSemaphore (OpenBoard: SingleApplication) si chiudono all'avvio. Questa libreria, caricata
 * con LD_PRELOAD (/etc/profile.d/gbos-display.sh), le sostituisce:
 *   - shm*: un file in /dev/shm per chiave (gbos-sysv-shm-<chiave>), mappato con mmap; gli id valgono nel processo.
 *   - sem*: un semaforo POSIX con nome per chiave e indice (sem_open), SETVAL/GETVAL/IPC_RMID, semop con IPC_NOWAIT.
 * Limiti: niente SEM_UNDO, shm_nattch conta solo il processo stesso. Basta per le app (non per i server X).
 *
 * Compilata senza libc dell'NDK (solo prototipi qui sotto, simboli risolti dalla glibc di Debian al caricamento):
 *   scripts/linux/sysv-shim/build.sh
 */
typedef unsigned long size_t;
typedef long ssize_t;
typedef long off_t;
typedef int key_t;
typedef unsigned int mode_t;
typedef struct { long __align[4]; } sem_t;   /* opaco: solo puntatori */

struct stat_ { unsigned long dev, ino; unsigned int mode, nlink, uid, gid; unsigned long rdev, pad1; long size;
               int blksize, pad2; long blocks; long t[6]; unsigned int unused[2]; };

extern int open(const char *, int, ...);
extern int close(int);
extern int ftruncate(int, off_t);
extern int fstat(int, struct stat_ *);
extern void *mmap(void *, size_t, int, int, int, off_t);
extern int munmap(void *, size_t);
extern int unlink(const char *);
extern int snprintf(char *, size_t, const char *, ...);
extern int *__errno_location(void);
extern int getpid(void);
extern long time(long *);
extern sem_t *sem_open(const char *, int, ...);
extern int sem_post(sem_t *);
extern int sem_wait(sem_t *);
extern int sem_trywait(sem_t *);
extern int sem_getvalue(sem_t *, int *);
extern int sem_unlink(const char *);

#define O_RDWR 02
#define O_CREAT 0100
#define O_EXCL 0200
#define PROT_READ 1
#define PROT_WRITE 2
#define MAP_SHARED 1
#define MAP_FAILED ((void *)-1)
#define IPC_PRIVATE 0
#define IPC_CREAT 01000
#define IPC_EXCL 02000
#define IPC_NOWAIT 04000
#define IPC_RMID 0
#define IPC_SET 1
#define IPC_STAT 2
#define SHM_RDONLY 010000
#define GETVAL 12
#define SETVAL 16
#define ENOENT 2
#define EINVAL 22
#define EAGAIN 11
#define EEXIST 17
#define ENOMEM 12

#define err(e) (*__errno_location() = (e), -1)

/* glibc aarch64 (asm-generic): struct ipc_perm 48 byte, struct shmid_ds 112 */
struct ipc_perm_ { key_t key; unsigned int uid, gid, cuid, cgid, mode; unsigned short seq, pad; unsigned long r1, r2; };
struct shmid_ds_ { struct ipc_perm_ perm; size_t segsz; long atime, dtime, ctime; int cpid, lpid;
                   unsigned long nattch, r5, r6; };
struct sembuf_ { unsigned short num; short op; short flg; };

#define MAXID 64
static struct { int used; key_t key; char path[96]; size_t size; mode_t mode; } shms[MAXID];
static struct { void *addr; size_t size; int id; } maps[MAXID];
static struct { int used; key_t key; int n; sem_t *s[16]; char name[16][64]; } sems[MAXID];
static int privn;

static void shm_path(char *p, key_t key) {
    if (key == IPC_PRIVATE) snprintf(p, 96, "/dev/shm/gbos-sysv-shm-p%d-%d", getpid(), ++privn);
    else snprintf(p, 96, "/dev/shm/gbos-sysv-shm-%x", (unsigned)key);
}

int shmget(key_t key, size_t size, int flg) {
    char p[96]; shm_path(p, key);
    int of = O_RDWR | ((flg & IPC_CREAT) || key == IPC_PRIVATE ? O_CREAT : 0) | ((flg & IPC_EXCL) ? O_EXCL : 0);
    int fd = open(p, of, flg & 0777 ? flg & 0777 : 0600);
    if (fd < 0) return -1;
    struct stat_ st;
    if (fstat(fd, &st) < 0) { close(fd); return -1; }
    if ((size_t)st.size < size && ftruncate(fd, size) < 0) { close(fd); return -1; }
    if (size == 0) size = st.size;
    close(fd);
    for (int i = 0; i < MAXID; i++) if (shms[i].used && shms[i].key == key && key != IPC_PRIVATE) {
        if (shms[i].size < size) shms[i].size = size;
        return i + 1;
    }
    for (int i = 0; i < MAXID; i++) if (!shms[i].used) {
        shms[i].used = 1; shms[i].key = key; shms[i].size = size; shms[i].mode = flg & 0777;
        snprintf(shms[i].path, 96, "%s", p);
        return i + 1;
    }
    return err(ENOMEM);
}

void *shmat(int id, const void *addr, int flg) {
    (void)addr;
    if (id < 1 || id > MAXID || !shms[id - 1].used) return (void *)(long)err(EINVAL);
    int ro = flg & SHM_RDONLY;
    int fd = open(shms[id - 1].path, O_RDWR);
    if (fd < 0) return (void *)-1;
    struct stat_ st; fstat(fd, &st);
    size_t sz = st.size;
    void *m = mmap(0, sz, PROT_READ | (ro ? 0 : PROT_WRITE), MAP_SHARED, fd, 0);
    close(fd);
    if (m == MAP_FAILED) return m;
    for (int i = 0; i < MAXID; i++) if (!maps[i].addr) { maps[i].addr = m; maps[i].size = sz; maps[i].id = id; break; }
    return m;
}

int shmdt(const void *addr) {
    for (int i = 0; i < MAXID; i++) if (maps[i].addr == addr) {
        munmap(maps[i].addr, maps[i].size); maps[i].addr = 0; return 0;
    }
    return err(EINVAL);
}

int shmctl(int id, int cmd, struct shmid_ds_ *buf) {
    if (id < 1 || id > MAXID || !shms[id - 1].used) return err(EINVAL);
    if (cmd == IPC_RMID) { unlink(shms[id - 1].path); shms[id - 1].used = 0; return 0; }
    if (cmd == IPC_STAT && buf) {
        char *b = (char *)buf; for (unsigned i = 0; i < sizeof *buf; i++) b[i] = 0;
        int fd = open(shms[id - 1].path, O_RDWR);
        struct stat_ st; st.size = shms[id - 1].size; st.uid = 0; st.gid = 0;
        if (fd >= 0) { fstat(fd, &st); close(fd); }
        buf->perm.key = shms[id - 1].key; buf->perm.uid = buf->perm.cuid = st.uid;
        buf->perm.gid = buf->perm.cgid = st.gid; buf->perm.mode = shms[id - 1].mode ? shms[id - 1].mode : 0600;
        buf->segsz = st.size; buf->ctime = time(0); buf->cpid = getpid();
        for (int i = 0; i < MAXID; i++) if (maps[i].addr && maps[i].id == id) buf->nattch++;
        return 0;
    }
    if (cmd == IPC_SET) return 0;
    return err(EINVAL);
}

static sem_t *sem_of(int id, int num) {
    if (id < 1 || id > MAXID || !sems[id - 1].used || num < 0 || num >= sems[id - 1].n) return 0;
    return sems[id - 1].s[num];
}

int semget(key_t key, int n, int flg) {
    if (n <= 0) n = 1;
    if (n > 16) return err(EINVAL);
    for (int i = 0; i < MAXID; i++) if (sems[i].used && sems[i].key == key && key != IPC_PRIVATE) return i + 1;
    for (int i = 0; i < MAXID; i++) if (!sems[i].used) {
        for (int j = 0; j < n; j++) {
            if (key == IPC_PRIVATE) snprintf(sems[i].name[j], 64, "/gbos-sysv-sem-p%d-%d-%d", getpid(), i, j);
            else snprintf(sems[i].name[j], 64, "/gbos-sysv-sem-%x-%d", (unsigned)key, j);
            int of = ((flg & IPC_CREAT) || key == IPC_PRIVATE ? O_CREAT : 0) | ((flg & IPC_EXCL) ? O_EXCL : 0);
            sems[i].s[j] = of ? sem_open(sems[i].name[j], of, flg & 0777 ? flg & 0777 : 0600, 0)
                              : sem_open(sems[i].name[j], 0);
            if (!sems[i].s[j]) return -1;   /* SEM_FAILED = NULL nella glibc */
        }
        sems[i].used = 1; sems[i].key = key; sems[i].n = n;
        return i + 1;
    }
    return err(ENOMEM);
}

int semop(int id, struct sembuf_ *ops, size_t nops) {
    for (size_t k = 0; k < nops; k++) {
        sem_t *s = sem_of(id, ops[k].num);
        if (!s) return err(EINVAL);
        int op = ops[k].op;
        for (; op > 0; op--) if (sem_post(s) < 0) return -1;
        for (; op < 0; op++) {
            if (ops[k].flg & IPC_NOWAIT) { if (sem_trywait(s) < 0) return err(EAGAIN); }
            else while (sem_wait(s) < 0) if (*__errno_location() != 4) return -1;   /* EINTR: riprova */
        }
    }
    return 0;
}

int semtimedop(int id, struct sembuf_ *ops, size_t nops, const void *t) { (void)t; return semop(id, ops, nops); }

int semctl(int id, int num, int cmd, ...) {
    __builtin_va_list ap; __builtin_va_start(ap, cmd);
    long arg = __builtin_va_arg(ap, long);
    __builtin_va_end(ap);
    if (cmd == IPC_RMID) {
        if (id < 1 || id > MAXID || !sems[id - 1].used) return err(EINVAL);
        for (int j = 0; j < sems[id - 1].n; j++) sem_unlink(sems[id - 1].name[j]);
        sems[id - 1].used = 0;
        return 0;
    }
    sem_t *s = sem_of(id, num);
    if (!s) return err(EINVAL);
    int v = 0;
    if (cmd == GETVAL) { sem_getvalue(s, &v); return v; }
    if (cmd == SETVAL) {
        int want = (int)arg;
        sem_getvalue(s, &v);
        while (v < want) { sem_post(s); v++; }
        while (v > want && sem_trywait(s) == 0) v--;
        return 0;
    }
    if (cmd == IPC_STAT || cmd == IPC_SET) return 0;
    return err(EINVAL);
}
