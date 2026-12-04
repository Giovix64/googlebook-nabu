// gbos-slot: cambio dello slot A/B come lo fa il bootloader Qualcomm (ABL) del Xiaomi Pad 5 con
// "fastboot set_active". Ricavato confrontando le GPT originali Xiaomi con quelle scritte da ABL:
//   1. per OGNI coppia X_a/X_b sullo stesso disco i TIPI delle due partizioni si scambiano (il firmware
//      cerca per tipo le partizioni dello slot attivo), solo quando lo slot cambia;
//   2. bit "attivo" (50) acceso su tutte le partizioni del nuovo slot e spento sulle altre (anche
//      xbl_a/xbl_b, che stanno su dischi diversi); boot_<nuovo>: priorità 3, tentativi 7, niente
//      "unbootable"/"successful"; boot_<vecchio>: priorità 2;
//   3. LUN di avvio del chip UFS (bBootLunEn): 1 = slot a (xbl_a), 2 = slot b (xbl_b).
// GPT di riserva (0.4.26): fa fede la PRIMARIA (è quella che legge ABL; deve essere valida). Una riserva diversa
// viene riallineata alla primaria al primo cambio; una riserva assente/corrotta viene ricostruita solo se la sua
// posizione (ultimo settore del disco, voci subito prima) è sicuramente fuori dalle partizioni, altrimenti si
// scrive solo la primaria. Prima ci si rifiutava del tutto ("GPT di riserva assente o diversa") e su alcuni tablet
// gli aggiornamenti dal tablet non riuscivano mai a cambiare slot.
// Tablet con Windows (progetto WOA nabu) o Linux in dual boot: le guide ridimensionano userdata su sda e
// aggiungono partizioni (esp, win, linux...: senza _a/_b, non toccate). Windows 24H2 inoltre SPOSTA le voci della
// GPT (la guida WOA ripara con "fixgpt" = gdisk x/j/k) perché il bootloader le cerca nella posizione standard.
// Quando un disco va scritto, gbos-slot riporta le voci PRIMARIE al settore 2 (come su tutti i dischi Xiaomi), se
// quello spazio è libero; se non lo è le aggiorna dove sono (è lì che le legge il bootloader che sta avviando
// Android): chi ha Windows o Linux deve poter aggiornare. Le voci di RISERVA non si spostano mai (servono solo se la
// primaria è rovinata). Layout Xiaomi letto dal tablet: voci di riserva a ultimo settore - (primo utilizzabile - 2),
// cioè lo stesso spazio riservato all'inizio (4 settori su sda/sdb/sdc/sde, 1 su sdd/sdf), NON subito dopo le voci.
// La versione precedente faceva solo il punto 2: tipi e flag su slot diversi, tablet fermo in fastboot.
//
//   gbos-slot show                  slot attivo, tentativi, LUN di avvio
//   gbos-slot set-active a|b        cambio di slot completo (prima calcola tutto, poi scrive)
//   gbos-slot mark-successful _a|_b avvio riuscito: "successful" e tentativi 7 su boot_X (come l'HAL Qualcomm)
//
// Prove senza tablet: GBOS_SLOT_DEVS="disco0.img disco1.img ..." (immagini con GPT); il LUN di avvio
// non viene toccato.
// Compilazione: aarch64-linux-gnu-gcc -static -O2 -o gbos-slot gbos-slot.c
#include <fcntl.h>
#include <linux/bsg.h>
#include <linux/fs.h>
#include <scsi/sg.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/stat.h>
#include <sys/sysmacros.h>
#include <unistd.h>

#define PRIO_SHIFT 48
#define ACTIVE (1ULL << 50)
#define RETRY_SHIFT 51
#define SUCCESS (1ULL << 54)
#define UNBOOTABLE (1ULL << 55)
#define MAXDISKS 8

static uint32_t crc32(const uint8_t *p, size_t n) {
    uint32_t c = 0xFFFFFFFF;
    while (n--) { c ^= *p++; for (int k = 0; k < 8; k++) c = (c >> 1) ^ (0xEDB88320 & -(c & 1)); }
    return ~c;
}

struct hdr {
    char sig[8]; uint32_t rev, size, crc, res; uint64_t cur, alt, first, last; uint8_t guid[16];
    uint64_t entries; uint32_t n, esize, ecrc;
} __attribute__((packed));

struct copy { uint64_t hlba; uint8_t *hb, *e; size_t elen; };     // copia primaria o di riserva
struct disk {
    char path[256]; int fd; uint32_t ss; struct copy c[2];
    int backup;          // 1 = c[1] valida, 2 = c[1] ricostruita dalla primaria (da scrivere)
    uint64_t esec;       // settori occupati dalle voci
    int move0;           // voci primarie fuori posto, spostabili al settore 2
    int odd;             // voci primarie fuori posto e NON spostabili: aggiornate dove sono
};

static struct disk disks[MAXDISKS];
static int ndisks;

static void name_of(const uint8_t *e, char *out) {
    int i; for (i = 0; i < 36 && e[56 + 2 * i]; i++) out[i] = e[56 + 2 * i];
    out[i] = 0;
}

static int load_copy(struct disk *d, uint64_t hlba, struct copy *c) {
    c->hb = malloc(d->ss);
    if (pread(d->fd, c->hb, d->ss, (off_t)(hlba * d->ss)) != (ssize_t)d->ss || memcmp(c->hb, "EFI PART", 8)) return -1;
    struct hdr *h = (struct hdr *)c->hb;
    uint32_t want = h->crc; h->crc = 0;
    uint32_t got = crc32(c->hb, h->size);
    h->crc = want;
    if (got != want) return -1;
    c->elen = (size_t)h->n * h->esize; c->e = malloc(c->elen); c->hlba = hlba;
    if (pread(d->fd, c->e, c->elen, (off_t)(h->entries * d->ss)) != (ssize_t)c->elen) return -1;
    return crc32(c->e, c->elen) == h->ecrc ? 0 : -1;
}

static void open_disk(const char *path, int rw) {
    struct disk *d = &disks[ndisks];
    snprintf(d->path, sizeof d->path, "%s", path);
    d->fd = open(path, rw ? O_RDWR : O_RDONLY);
    if (d->fd < 0) return;
    uint32_t cand[3] = {0, 4096, 512};
    if (ioctl(d->fd, BLKSSZGET, &cand[0]) < 0) cand[0] = 0;
    for (int k = 0; k < 3; k++) {
        if (!cand[k]) continue;
        d->ss = cand[k];
        if (load_copy(d, 1, &d->c[0]) != 0) continue;
        struct hdr *h0 = (struct hdr *)d->c[0].hb;
        uint64_t bytes = 0, last = 0;
        if (ioctl(d->fd, BLKGETSIZE64, &bytes) == 0 && bytes) last = bytes / d->ss - 1;
        else { struct stat st; if (fstat(d->fd, &st) == 0 && st.st_size) last = (uint64_t)st.st_size / d->ss - 1; }
        d->backup = load_copy(d, h0->alt, &d->c[1]) == 0;
        if (!d->backup && last && last != h0->alt && (d->backup = load_copy(d, last, &d->c[1]) == 0))
            fprintf(stderr, "%s: GPT di riserva all'ultimo settore, non dove indica la primaria (%llu)\n", path,
                    (unsigned long long)h0->alt);
        if (d->backup && d->c[0].elen != d->c[1].elen) {          // altra struttura: come se non ci fosse
            fprintf(stderr, "%s: GPT di riserva con un numero di voci diverso\n", path);
            d->backup = 0;
        }
        if (d->backup && memcmp(d->c[0].e, d->c[1].e, d->c[0].elen)) {
            // diversa: si segue la primaria; si elencano le voci diverse per il log
            fprintf(stderr, "%s: GPT di riserva diversa dalla primaria (vale la primaria, la riserva sarà riallineata):",
                    path);
            struct hdr *h1 = (struct hdr *)d->c[1].hb;
            for (uint32_t j = 0; j < h0->n && j < h1->n; j++) {
                uint8_t *a = d->c[0].e + (size_t)j * h0->esize, *b = d->c[1].e + (size_t)j * h1->esize;
                if (memcmp(a, b, h0->esize < h1->esize ? h0->esize : h1->esize)) {
                    char n0[40], n1[40]; name_of(a, n0); name_of(b, n1);
                    fprintf(stderr, " %s%s%s", n0[0] ? n0 : "(vuota)", strcmp(n0, n1) ? "/" : "", strcmp(n0, n1) ? n1 : "");
                }
            }
            fprintf(stderr, "\n");
        } else if (!d->backup) {
            // assente o corrotta: ricostruita solo in una posizione sicura (ultimo settore, voci dopo l'ultima partizione)
            // posizione Xiaomi: stesso spazio riservato in cima al disco (primo utilizzabile - 2), almeno le voci
            uint64_t esec = (d->c[0].elen + d->ss - 1) / d->ss, res = h0->first > 2 ? h0->first - 2 : 0;
            if (res > esec) esec = res;
            if (last && h0->alt == last && last > esec && last - esec > h0->last) {
                struct copy *c = &d->c[1];
                c->hb = malloc(d->ss); memcpy(c->hb, d->c[0].hb, d->ss);
                c->elen = d->c[0].elen; c->e = malloc(c->elen); memcpy(c->e, d->c[0].e, c->elen);
                c->hlba = last;
                struct hdr *h = (struct hdr *)c->hb;
                h->cur = last; h->alt = 1; h->entries = last - esec;
                d->backup = 2;                                             // da scrivere anche se il disco non cambia
                fprintf(stderr, "%s: GPT di riserva assente o corrotta: sarà ricostruita dalla primaria\n", path);
            } else
                fprintf(stderr, "%s: GPT di riserva assente o corrotta e posizione non sicura: scrivo solo la primaria\n", path);
        }
        // posizione delle voci (Windows 24H2 le sposta): standard = settore 2 / subito prima della riserva
        d->esec = (d->c[0].elen + d->ss - 1) / d->ss;
        if (h0->entries != 2) {
            if (2 + d->esec <= h0->first) d->move0 = 1; else d->odd = 1;
            fprintf(stderr, "%s: voci della GPT primaria al settore %llu invece che al 2 (Windows?)%s\n", path,
                    (unsigned long long)h0->entries, d->odd ? ": posizione standard occupata, verranno aggiornate dove sono"
                    : ": verranno riportate al settore 2 alla prossima scrittura");
        }
        ndisks++;
        return;
    }
    close(d->fd);
}

static uint8_t *find(const char *name, struct disk **dd) {
    for (int i = 0; i < ndisks; i++) {
        struct hdr *h = (struct hdr *)disks[i].c[0].hb;
        for (uint32_t j = 0; j < h->n; j++) {
            uint8_t *p = disks[i].c[0].e + (size_t)j * h->esize; char nm[40]; name_of(p, nm);
            if (!strcmp(nm, name)) { if (dd) *dd = &disks[i]; return p; }
        }
    }
    return NULL;
}

static uint64_t attr(const uint8_t *p) { uint64_t a; memcpy(&a, p + 48, 8); return a; }
static void set_attr(uint8_t *p, uint64_t a) { memcpy(p + 48, &a, 8); }

static char active_by_flags(void) {
    uint8_t *a = find("boot_a", NULL), *b = find("boot_b", NULL);
    if (!a || !b) return '?';
    if ((attr(b) & ACTIVE) && !(attr(a) & ACTIVE)) return 'b';
    if ((attr(a) & ACTIVE) && !(attr(b) & ACTIVE)) return 'a';
    return '?';
}

// ---------------------------------------------------------------- LUN di avvio (UFS bBootLunEn, via BSG)
struct ufs_query { uint8_t opcode, idn, index, selector; uint16_t osf, length; uint32_t value, res[2]; } __attribute__((packed));
struct ufs_req { uint32_t msgcode; uint32_t dw[3]; struct ufs_query qr; uint32_t pad[4]; } __attribute__((packed));
struct ufs_rep { int32_t result; uint32_t rcv_len; uint32_t dw[3]; struct ufs_query qr; uint32_t pad[4]; } __attribute__((packed));

static int bsg_fd(void) {
    const char *node = "/dev/gbos-ufs-bsg";
    char buf[32] = {0}; unsigned ma, mi;
    FILE *f = fopen("/sys/class/bsg/ufs-bsg0/dev", "r");
    if (!f) return -1;
    int ok = fgets(buf, sizeof buf, f) && sscanf(buf, "%u:%u", &ma, &mi) == 2;
    fclose(f);
    if (!ok) return -1;
    unlink(node);
    if (mknod(node, S_IFCHR | 0600, makedev(ma, mi)) < 0) return -1;
    int fd = open(node, O_RDWR);
    unlink(node);
    return fd;
}

// legge (write=0) o scrive bBootLunEn; ritorna il valore letto, 0 se scritto, -1 su errore
static long boot_lun(int write, uint32_t value) {
    int fd = bsg_fd();
    if (fd < 0) return -1;
    struct ufs_req rq; struct ufs_rep rp;
    memset(&rq, 0, sizeof rq); memset(&rp, 0, sizeof rp);
    rq.msgcode = 0x16;                                              // UPIU_TRANSACTION_QUERY_REQ
    rq.dw[0] = __builtin_bswap32(0x16u << 24);
    rq.dw[1] = __builtin_bswap32((write ? 0x81u : 0x01u) << 16);    // richiesta standard di scrittura/lettura
    rq.qr.opcode = write ? 0x04 : 0x03;                             // WRITE_ATTR / READ_ATTR
    rq.qr.idn = 0x00;                                               // bBootLunEn
    rq.qr.value = __builtin_bswap32(value);
    struct sg_io_v4 io; memset(&io, 0, sizeof io);
    io.guard = 'Q'; io.protocol = BSG_PROTOCOL_SCSI; io.subprotocol = BSG_SUB_PROTOCOL_SCSI_TRANSPORT;
    io.request_len = sizeof rq; io.request = (uintptr_t)&rq;
    io.max_response_len = sizeof rp; io.response = (uintptr_t)&rp;
    int r = ioctl(fd, SG_IO, &io);
    close(fd);
    if (r < 0 || rp.result) return -1;
    return write ? 0 : (long)__builtin_bswap32(rp.qr.value);
}

// ---------------------------------------------------------------- scrittura delle GPT modificate
static int modified(struct disk *d) {
    return crc32(d->c[0].e, d->c[0].elen) != ((struct hdr *)d->c[0].hb)->ecrc || d->backup == 2;
}

static void commit(void) {
    for (int i = 0; i < ndisks; i++) {
        struct disk *d = &disks[i];
        int copies = d->backup ? 2 : 1;
        if (!modified(d)) continue;                                 // disco non modificato: nemmeno riallineato
        if (d->backup) memcpy(d->c[1].e, d->c[0].e, d->c[0].elen);  // la riserva uguale alla primaria
        if (d->move0) ((struct hdr *)d->c[0].hb)->entries = 2;      // posizione standard (come fixgpt)
        if (d->backup) {                                            // primaria e riserva si puntano a vicenda
            ((struct hdr *)d->c[0].hb)->alt = d->c[1].hlba;
            ((struct hdr *)d->c[1].hb)->cur = d->c[1].hlba; ((struct hdr *)d->c[1].hb)->alt = 1;
        }
        for (int k = 0; k < copies; k++) {
            struct hdr *h = (struct hdr *)d->c[k].hb;
            h->ecrc = crc32(d->c[k].e, d->c[k].elen); h->crc = 0; h->crc = crc32(d->c[k].hb, h->size);
        }
        for (int k = copies - 1; k >= 0; k--) {                     // riserva prima, primaria per ultima; voci, poi intestazione
            struct hdr *h = (struct hdr *)d->c[k].hb;
            if (pwrite(d->fd, d->c[k].e, d->c[k].elen, (off_t)(h->entries * d->ss)) != (ssize_t)d->c[k].elen ||
                pwrite(d->fd, d->c[k].hb, d->ss, (off_t)(d->c[k].hlba * d->ss)) != (ssize_t)d->ss) {
                perror(d->path); exit(1);
            }
        }
        fsync(d->fd);
    }
}

static int set_active(char want) {
    char cur = active_by_flags();
    int pairs = 0, swapped = 0;
    if (cur == '?') { fprintf(stderr, "slot attuale non chiaro dalle flag di boot_a/boot_b: non tocco niente\n"); return 1; }
    if (!getenv("GBOS_SLOT_DEVS")) {                                // il LUN deve essere leggibile prima di iniziare
        long lun = boot_lun(0, 0);
        if (lun != 1 && lun != 2) { fprintf(stderr, "LUN di avvio non leggibile (%ld): non tocco niente\n", lun); return 1; }
    }
    for (int i = 0; i < ndisks; i++) {
        struct hdr *h = (struct hdr *)disks[i].c[0].hb;
        for (uint32_t j = 0; j < h->n; j++) {
            uint8_t *p = disks[i].c[0].e + (size_t)j * h->esize; char nm[40]; name_of(p, nm);
            size_t l = strlen(nm);
            if (l < 3 || nm[l - 2] != '_' || nm[l - 1] != 'a') continue;
            char bn[40]; snprintf(bn, sizeof bn, "%.*s_b", (int)(l - 2), nm);
            struct disk *db; uint8_t *q = find(bn, &db);
            if (!q) continue;
            pairs++;
            uint8_t *pw = want == 'a' ? p : q, *po = want == 'a' ? q : p;   // nuovo slot / vecchio slot
            if (cur != want && db == &disks[i]) {                           // 1. tipi scambiati
                uint8_t t[16]; memcpy(t, p, 16); memcpy(p, q, 16); memcpy(q, t, 16); swapped++;
            }
            uint64_t aw = attr(pw) | ACTIVE, ao = attr(po) & ~ACTIVE;      // 2. bit attivo
            if (!strcmp(bn, "boot_b")) {
                aw &= ~((3ULL << PRIO_SHIFT) | (7ULL << RETRY_SHIFT) | SUCCESS | UNBOOTABLE);
                aw |= (3ULL << PRIO_SHIFT) | (7ULL << RETRY_SHIFT);
                ao = (ao & ~(3ULL << PRIO_SHIFT)) | (2ULL << PRIO_SHIFT);
            }
            set_attr(pw, aw); set_attr(po, ao);
        }
    }
    if (!pairs) { fprintf(stderr, "nessuna coppia A/B trovata\n"); return 1; }
    commit();
    printf("slot %c: %d coppie, %d tipi scambiati\n", want, pairs, swapped);
    if (!getenv("GBOS_SLOT_DEVS")) {                                       // 3. LUN di avvio
        uint32_t lun = want == 'a' ? 1 : 2;
        if (boot_lun(1, lun) < 0 || boot_lun(0, 0) != lun) { fprintf(stderr, "ATTENZIONE: LUN di avvio non aggiornato\n"); return 1; }
        printf("LUN di avvio: %u\n", lun);
    }
    return 0;
}

static int show(void) {
    for (const char *n = "ab"; *n; n++) {
        char bn[8]; snprintf(bn, sizeof bn, "boot_%c", *n);
        uint8_t *p = find(bn, NULL);
        if (!p) continue;
        uint64_t a = attr(p);
        printf("%s priority=%llu active=%d retry=%llu successful=%d unbootable=%d\n", bn,
               (unsigned long long)((a >> PRIO_SHIFT) & 3), !!(a & ACTIVE),
               (unsigned long long)((a >> RETRY_SHIFT) & 7), !!(a & SUCCESS), !!(a & UNBOOTABLE));
    }
    printf("slot attivo: %c\n", active_by_flags());
    if (!getenv("GBOS_SLOT_DEVS")) printf("LUN di avvio: %ld\n", boot_lun(0, 0));
    return 0;
}

static int mark_successful(const char *suffix) {
    char bn[8]; snprintf(bn, sizeof bn, "boot%s", suffix);
    uint8_t *p = find(bn, NULL);
    if (!p || (strcmp(suffix, "_a") && strcmp(suffix, "_b"))) { fprintf(stderr, "uso: mark-successful _a|_b\n"); return 1; }
    uint64_t a = attr(p);
    if ((a & SUCCESS) && ((a >> RETRY_SHIFT) & 7) == 7) { printf("%s già confermato\n", bn); return 0; }
    set_attr(p, (a & ~((7ULL << RETRY_SHIFT) | UNBOOTABLE)) | SUCCESS | (7ULL << RETRY_SHIFT));
    commit();
    printf("%s confermato\n", bn);
    return 0;
}

int main(int argc, char **argv) {
    int rw = argc >= 2 && strcmp(argv[1], "show");
    const char *devs = getenv("GBOS_SLOT_DEVS");
    if (devs) {
        char *s = strdup(devs);
        for (char *t = strtok(s, " "); t && ndisks < MAXDISKS; t = strtok(NULL, " ")) open_disk(t, rw);
    } else {
        for (char c = 'a'; c <= 'h' && ndisks < MAXDISKS; c++) {
            char p[32]; snprintf(p, sizeof p, "/dev/block/sd%c", c); open_disk(p, rw);
        }
    }
    if (!ndisks) { fprintf(stderr, "nessun disco con GPT valida\n"); return 1; }
    if (argc < 2 || !strcmp(argv[1], "show")) return show();
    if (!strcmp(argv[1], "set-active") && argc == 3 && (argv[2][0] == 'a' || argv[2][0] == 'b') && !argv[2][1])
        return set_active(argv[2][0]);
    if (!strcmp(argv[1], "mark-successful") && argc == 3) return mark_successful(argv[2]);
    fprintf(stderr, "uso: gbos-slot show | set-active a|b | mark-successful _a|_b\n");
    return 2;
}
