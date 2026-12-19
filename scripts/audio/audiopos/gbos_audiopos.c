/*
 * gbos_audiopos: corregge la posizione di riproduzione dell'HAL audio AIDL di esempio (StreamAlsa).
 *
 * Il difetto: StreamAlsa::refinePosition sovrascrive proxy->transferred con i frame che AudioFlinger ha
 * scritto nell'HAL e poi chiede ad alsa_utils "transferred - buffer ALSA + avail". Ma fra AudioFlinger e
 * ALSA c'e' una MonoPipe e il thread di I/O, che tengono fino a un intero blocco (4096 frame = 85 ms) non
 * ancora consegnato ad ALSA: la posizione avanza a scatti di 85 ms e sbaglia fino a +-43 ms. Le app video
 * (TikTok, Instagram...) sincronizzano il video su questa posizione e la correggono di continuo: eco,
 * suono doppio, ticchettio.
 *
 * Correzione (caricata con LD_PRELOAD nel servizio vendor.audio-hal-aidl):
 *   - proxy_write_with_retries: conta i frame davvero consegnati ad ALSA (per ogni proxy);
 *   - proxy_get_presentation_position: usa "frame consegnati ad ALSA + C" al posto dei frame scritti da
 *     AudioFlinger, dove C e' lo scarto costante fra i due contatori (il minimo osservato di
 *     transferred - consegnati: quando la pipe e' vuota la differenza e' solo l'origine dei contatori);
 *   - proxy_open / proxy_close: azzerano lo stato del proxy.
 * Struttura alsa_device_proxy (libalsautilsv2 dell'APEX com.android.hardware.audio, controllata col
 * disassemblato): pcm a 0x48, frame_size a 0x50, transferred a 0x58.
 * Se qualcosa non torna (simboli mancanti, frame_size 0) si comporta come l'originale.
 *
 * In piu', solo se il binario dell'HAL e' quello atteso (build-id controllato), nelle vtable di
 * StreamPrimary (In, Out e di costruzione; sia quelle dirette sia quelle del sotto-oggetto virtuale
 * StreamCommonImpl, che e' da dove le chiama il worker dello stream) si sostituiscono due voci:
 *   - refinePosition: l'originale non fa nulla, quindi ad AudioFlinger arriva "frame ricevuti, adesso"
 *     (a scatti di 4096 frame e senza i ~430 ms di buffer). Per l'uscita si chiama invece
 *     StreamAlsaBase::refinePosition, che legge la posizione vera da ALSA (corretta qui sopra).
 *     Ingresso e stream finti (stub) restano come prima.
 *   - transfer (uscita): invece del ritmo a orologio con scarto dei blocchi ("skipping transfer") e trabocco
 *     della pipe ("dropping 4096 frames"), si aspetta posto nella pipe: vedi my_transfer.
 */
#define _GNU_SOURCE
#include <dlfcn.h>
#include <pthread.h>
#include <stdatomic.h>
#include <stdint.h>
#include <string.h>
#include <time.h>
#include <android/log.h>
#include <link.h>
#include <sys/mman.h>
#include <unistd.h>

#define TAG "gbos_audiopos"
#define OFF_PCM 0x48
#define OFF_FRAME_SIZE 0x50
#define OFF_TRANSFERRED 0x58
#define MAX_PROXIES 8
#define OFF_RATE 0x0c
#define OFF_PERIOD_SIZE 0x10

struct pcm;
typedef int (*get_pos_t)(const void *, uint64_t *, struct timespec *);
typedef int (*write_t)(void *, const void *, unsigned int, int);
typedef int (*open_t)(void *);
typedef void (*close_t)(void *);
typedef int (*htimestamp_t)(struct pcm *, unsigned int *, struct timespec *);
typedef unsigned int (*bufsize_t)(const struct pcm *);

struct slot {
    _Atomic(const void *) proxy;
    _Atomic uint64_t delivered;  /* frame consegnati ad ALSA da proxy_open */
    _Atomic uint64_t sent;       /* frame messi nella pipe da my_transfer da proxy_open */
    _Atomic int64_t last_pos;    /* ultima posizione riprodotta vista (frame, dominio di AudioFlinger) */
    _Atomic int64_t last_pos_ns; /* quando e' stata vista cambiare (CLOCK_MONOTONIC) */
    _Atomic int64_t offset;      /* C: minimo di transferred - delivered */
    _Atomic int has_offset;
    uint64_t calls, last_log_ns;
    int64_t last_corr;
};

static struct slot slots[MAX_PROXIES];
static get_pos_t real_get_pos;
static write_t real_write;
static open_t real_open;
static close_t real_close;
static htimestamp_t p_htimestamp;
static bufsize_t p_bufsize;
static pthread_once_t once = PTHREAD_ONCE_INIT;
static int enabled;

static void init(void) {
    real_get_pos = (get_pos_t)dlsym(RTLD_NEXT, "proxy_get_presentation_position");
    real_write = (write_t)dlsym(RTLD_NEXT, "proxy_write_with_retries");
    real_open = (open_t)dlsym(RTLD_NEXT, "proxy_open");
    real_close = (close_t)dlsym(RTLD_NEXT, "proxy_close");
    p_htimestamp = (htimestamp_t)dlsym(RTLD_DEFAULT, "pcm_get_htimestamp");
    p_bufsize = (bufsize_t)dlsym(RTLD_DEFAULT, "pcm_get_buffer_size");
    enabled = real_get_pos && real_write && real_open && real_close && p_htimestamp && p_bufsize;
    __android_log_print(enabled ? ANDROID_LOG_INFO : ANDROID_LOG_ERROR, TAG,
                        enabled ? "attivo: posizione corretta per i frame fermi nella pipe"
                                : "simboli mancanti, disattivato");
}

#define FIELD(p, off, type) (*(type *)((const char *)(p) + (off)))

static struct slot *find(const void *proxy, int create) {
    for (int i = 0; i < MAX_PROXIES; i++)
        if (atomic_load(&slots[i].proxy) == proxy) return &slots[i];
    if (!create) return NULL;
    for (int i = 0; i < MAX_PROXIES; i++) {
        const void *expected = NULL;
        if (atomic_compare_exchange_strong(&slots[i].proxy, &expected, proxy)) return &slots[i];
    }
    return NULL;
}

static void reset(struct slot *s) {
    atomic_store(&s->delivered, 0);
    atomic_store(&s->sent, 0);
    atomic_store(&s->last_pos, -1);
    atomic_store(&s->last_pos_ns, 0);
    atomic_store(&s->offset, 0);
    atomic_store(&s->has_offset, 0);
    s->calls = 0;
}

int proxy_open(void *proxy) {
    pthread_once(&once, init);
    if (!real_open) return -38;
    int ret = real_open(proxy);
    if (enabled) {
        struct slot *s = find(proxy, 1);
        if (s) reset(s);
    }
    return ret;
}

void proxy_close(void *proxy) {
    pthread_once(&once, init);
    if (enabled) {
        struct slot *s = find(proxy, 0);
        if (s) { reset(s); atomic_store(&s->proxy, NULL); }
    }
    if (real_close) real_close(proxy);
}

int proxy_write_with_retries(void *proxy, const void *data, unsigned int count, int tries) {
    pthread_once(&once, init);
    if (!real_write) return -38;
    int ret = real_write(proxy, data, count, tries);
    if (ret == 0 && enabled) {
        size_t fs = FIELD(proxy, OFF_FRAME_SIZE, size_t);
        struct slot *s = find(proxy, 1);
        if (s && fs) atomic_fetch_add(&s->delivered, count / fs);
    }
    return ret;
}

static int64_t now_ns(void) {
    struct timespec t;
    clock_gettime(CLOCK_MONOTONIC, &t);
    return (int64_t)t.tv_sec * 1000000000LL + t.tv_nsec;
}

/*
 * Il driver q6asm aggiorna la posizione hardware solo a fine periodo (4096 frame = 85 ms), ma ALSA le associa
 * l'ora della lettura: chiesta a meta' periodo, la coppia (posizione, ora) sbaglia fino a 85 ms. Qui si ricorda
 * l'istante in cui la posizione e' cambiata (la si guarda ogni millisecondo mentre AudioFlinger aspetta in
 * my_transfer, e a ogni lettura) e si riporta quella coppia, coerente a ~1 ms. Solo aumenti: una lettura presa
 * mentre il thread di I/O ha scritto in ALSA ma non ancora aggiornato "delivered" darebbe un valore piu' basso.
 * Ritorna la posizione attuale (o -1).
 */
static int64_t observe(struct slot *s, struct pcm *pcm) {
    if (!atomic_load(&s->has_offset)) return -1;
    unsigned int avail = 0, kbuf = p_bufsize(pcm);
    struct timespec ts;
    if (p_htimestamp(pcm, &avail, &ts) != 0) return -1;
    if (avail > kbuf) avail = kbuf;
    int64_t pos = (int64_t)atomic_load(&s->delivered) + atomic_load(&s->offset) - (int64_t)kbuf + (int64_t)avail;
    if (pos > atomic_load(&s->last_pos)) {
        atomic_store(&s->last_pos_ns, now_ns());
        atomic_store(&s->last_pos, pos);
    }
    return pos;
}

int proxy_get_presentation_position(const void *proxy, uint64_t *frames, struct timespec *ts) {
    pthread_once(&once, init);
    if (!real_get_pos) return -1;
    struct slot *s = enabled ? find(proxy, 0) : NULL;
    struct pcm *pcm = FIELD(proxy, OFF_PCM, struct pcm *);
    if (!s || !pcm) return real_get_pos(proxy, frames, ts);

    /* transferred = frame scritti da AudioFlinger (impostato da refinePosition un attimo prima) */
    int64_t written = (int64_t)FIELD(proxy, OFF_TRANSFERRED, uint64_t);
    int64_t delivered = (int64_t)atomic_load(&s->delivered);
    int64_t diff = written - delivered;
    if (!atomic_load(&s->has_offset) || diff < atomic_load(&s->offset)) {
        atomic_store(&s->offset, diff);
        atomic_store(&s->has_offset, 1);
    }
    int64_t played_base = delivered + atomic_load(&s->offset);

    if (observe(s, pcm) < 0 && atomic_load(&s->last_pos) < 0) return -1;
    int64_t pos = atomic_load(&s->last_pos), at = atomic_load(&s->last_pos_ns);
    if (pos < 0) return -1;
    /* posizione ferma da piu' di 2 periodi (pausa, vuoto): ora attuale, cosi' AudioFlinger vede che e' ferma */
    unsigned int rate = FIELD(proxy, OFF_RATE, unsigned int), period = FIELD(proxy, OFF_PERIOD_SIZE, unsigned int);
    int64_t n = now_ns();
    if (rate && n - at > 2LL * period * 1000000000LL / rate) at = n;
    *frames = (uint64_t)pos;
    ts->tv_sec = at / 1000000000LL;
    ts->tv_nsec = at % 1000000000LL;

    /* diagnostica: ogni 30 s quanto si e' corretto (frame fermi fra AudioFlinger e ALSA) */
    s->last_corr = written - played_base;
    s->calls++;
    uint64_t now = (uint64_t)ts->tv_sec * 1000000000ull + (uint64_t)ts->tv_nsec;
    if (now - s->last_log_ns > 30000000000ull) {
        s->last_log_ns = now;
        __android_log_print(ANDROID_LOG_INFO, TAG, "proxy %p: C=%lld, fermi ora %lld frame, letture %llu",
                            proxy, (long long)atomic_load(&s->offset), (long long)s->last_corr,
                            (unsigned long long)s->calls);
    }
    return 0;
}

/* ---------------- correzione della vtable di StreamPrimary ---------------- */

/* android.hardware.audio.service-aidl.example dell'APEX com.android.hardware.audio (vendor CL3B.260622.276.R5) */
static const unsigned char kBuildId[16] = {0x90, 0x7b, 0x93, 0xd3, 0x54, 0x3e, 0x09, 0xef,
                                           0x62, 0xb0, 0xe7, 0x13, 0x11, 0xb7, 0x28, 0x8a};
static const uintptr_t kSlots[] = {0x11ead8, 0x11ee30, 0x11f0a8}; /* voce transfer; +8 = refinePosition */
static const uintptr_t kThunkSlots[] = {0x11eba8, 0x11ef00, 0x11f178}; /* idem, sotto-oggetto virtuale */
#define ADDR_TRANSFER 0xd1b00      /* StreamPrimary::transfer */
#define ADDR_TRANSFER_THUNK 0xd1ef0 /* virtual thunk: this += *(vptr - 0x50) */
#define VCALL_TRANSFER (-0x50)
#define VCALL_REFINE (-0x58)       /* come nel virtual thunk di StreamAlsaBase::refinePosition */
#define ADDR_REFINE_NOP 0x441e0    /* StreamPrimary::refinePosition (return OK, fusa con altre) */
#define ADDR_REFINE_ALSA 0xd63b0   /* StreamAlsaBase::refinePosition */
#define OFF_IS_INPUT 0x84          /* StreamAlsaBase::mIsInput */
#define OFF_PROXIES_BEGIN 0xd8     /* StreamAlsaBase::mAlsaDeviceProxies */
#define OFF_PROXIES_END 0xe0
#define OFF_IS_ASYNC 0x139         /* StreamPrimary::mIsAsynchronous */
#define OFF_SINKS_BEGIN 0xf0       /* StreamAlsaMonoPipe::mSinks (sp<MonoPipe>) */
#define OFF_SINKS_END 0xf8
#define ADDR_TRANSFER_ALSA 0xd5a70 /* StreamAlsaMonoPipe::transfer */
#define OFF_CUR_DEVICE 0x1c8       /* StreamPrimary::mCurrAlsaDeviceId, {-1,-1} = stub */

struct position { int64_t frames, timeNs; };
typedef int (*transfer_t)(void *, void *, size_t, size_t *, int32_t *);
typedef int (*refine_t)(void *, struct position *);
static transfer_t orig_transfer;
static refine_t orig_refine, alsa_refine;
static transfer_t alsa_transfer;
typedef ssize_t (*avail_write_t)(void *);
static avail_write_t p_avail_write; /* android::MonoPipe::availableToWrite (libnbaio_mono) */

/*
 * Uscita: StreamPrimary::transfer regola il ritmo con l'orologio della CPU (dorme fino all'ora "giusta") e quando
 * resta indietro scarta il blocco dopo. Ma la scheda audio consuma col suo orologio: il buffer si riempie piano
 * piano, la MonoPipe (4096 frame) trabocca e StreamAlsaMonoPipe butta 4096 frame ("incomplete data sent,
 * dropping"): 85 ms di audio persi, scatto e audio avanti rispetto al video. Qui invece si aspetta che nella pipe
 * ci sia posto per tutto il blocco, si scrive con StreamAlsaMonoPipe::transfer e poi si aspetta che la coda verso la
 * scheda scenda a meta' del buffer ALSA: il ritmo lo da' la scheda audio, niente scarti e niente perdite.
 */
static int my_transfer(void *self, void *buf, size_t frames, size_t *actual, int32_t *latency) {
    const char *o = (const char *)self;
    const int32_t *dev = (const int32_t *)(o + OFF_CUR_DEVICE);
    void *const *sinks = FIELD(o, OFF_SINKS_BEGIN, void *const *);
    if (FIELD(o, OFF_IS_INPUT, unsigned char) || FIELD(o, OFF_IS_ASYNC, unsigned char) ||
        (dev[0] == -1 && dev[1] == -1) || !p_avail_write ||
        FIELD(o, OFF_PROXIES_BEGIN, void *) == FIELD(o, OFF_PROXIES_END, void *) ||
        sinks == FIELD(o, OFF_SINKS_END, void *const *) || !sinks[0])
        return orig_transfer(self, buf, frames, actual, latency);
    /* Prima si scrive (come l'originale: il blocco appena mixato entra subito nella coda), poi si aspetta che la
       coda totale (ALSA + pipe + thread di I/O) scenda a meta' del buffer ALSA: in ALSA restano 170-256 ms con il
       buffer 1.0.19 da 16384 frame (il DSP prende il periodo successivo appena finito il precedente, quindi ne
       servono sempre almeno 2 scritti), e AudioFlinger mixa il blocco dopo solo quando serve. */
    const void *proxy = FIELD(FIELD(o, OFF_PROXIES_BEGIN, const char *), 8, const void *);
    struct pcm *pcm = proxy ? FIELD(proxy, OFF_PCM, struct pcm *) : NULL;
    struct slot *sl = (proxy && enabled) ? find(proxy, 0) : NULL;
    for (int waited = 0; waited < 200; waited++) {  /* posto nella pipe: di solito c'e' subito */
        ssize_t room = p_avail_write(sinks[0]);
        if (room < 0 || (size_t)room >= frames) break;
        usleep(1000);
    }
    int ret = alsa_transfer(self, buf, frames, actual, latency);
    if (ret != 0 || !sl || !pcm) return ret;
    atomic_fetch_add(&sl->sent, *actual);
    /* Latenza dichiarata ad AudioFlinger: la coda vera (al massimo meta' buffer + un blocco, 256 ms) invece di
       periodo x periodi (341 ms). AudioTrack calcola da qui il buffer minimo delle app: 3 blocchi invece di 4. */
    unsigned int rate = FIELD(proxy, OFF_RATE, unsigned int);
    if (rate && latency) *latency = (int32_t)(((uint64_t)p_bufsize(pcm) / 2 + frames) * 1000 / rate);
    for (int waited = 0; waited < 500; waited++) {  /* al massimo ~0,5 s */
        observe(sl, pcm);
        unsigned int avail = 0, kbuf = p_bufsize(pcm);
        struct timespec ts;
        if (p_htimestamp(pcm, &avail, &ts) != 0 || avail > kbuf) break;
        int64_t queued = (int64_t)(kbuf - avail) +
                         (int64_t)(atomic_load(&sl->sent) - atomic_load(&sl->delivered));
        if (queued <= (int64_t)kbuf / 2) break;
        usleep(1000);
    }
    return ret;
}

static int my_refine(void *self, struct position *pos) {
    const char *o = (const char *)self;
    const int32_t *dev = (const int32_t *)(o + OFF_CUR_DEVICE);
    if (FIELD(o, OFF_IS_INPUT, unsigned char) || (dev[0] == -1 && dev[1] == -1) ||
        FIELD(o, OFF_PROXIES_BEGIN, void *) == FIELD(o, OFF_PROXIES_END, void *))
        return orig_refine(self, pos);
    /* posizione vera da ALSA; se non c'e' ancora (riproduzione non partita) la posizione resta
       sconosciuta per AudioFlinger, invece di saltare indietro dopo */
    return alsa_refine(self, pos);
}

/* chiamate dal sotto-oggetto virtuale: si corregge this come farebbe il virtual thunk */
static inline void *adjust(void *self, long vcall) {
    return (char *)self + *(const intptr_t *)(*(const char **)self + vcall);
}
static int my_transfer_thunk(void *self, void *buf, size_t frames, size_t *actual, int32_t *latency) {
    return my_transfer(adjust(self, VCALL_TRANSFER), buf, frames, actual, latency);
}
static int my_refine_thunk(void *self, struct position *pos) {
    return my_refine(adjust(self, VCALL_REFINE), pos);
}

struct exe_info { uintptr_t base; int ok; };

static int exe_cb(struct dl_phdr_info *info, size_t size, void *data) {
    (void)size;
    struct exe_info *e = data;
    e->base = info->dlpi_addr;
    for (int i = 0; i < info->dlpi_phnum; i++) {
        const ElfW(Phdr) *ph = &info->dlpi_phdr[i];
        if (ph->p_type != PT_NOTE) continue;
        const char *p = (const char *)(info->dlpi_addr + ph->p_vaddr), *end = p + ph->p_memsz;
        while (p + sizeof(ElfW(Nhdr)) <= end) {
            const ElfW(Nhdr) *n = (const ElfW(Nhdr) *)p;
            const char *name = p + sizeof(*n), *desc = name + ((n->n_namesz + 3) & ~3u);
            if (n->n_type == NT_GNU_BUILD_ID && n->n_descsz == sizeof(kBuildId) &&
                memcmp(desc, kBuildId, sizeof(kBuildId)) == 0)
                e->ok = 1;
            p = desc + ((n->n_descsz + 3) & ~3u);
        }
    }
    return 1; /* il primo e' l'eseguibile */
}

__attribute__((constructor)) static void patch_stream_primary(void) {
    pthread_once(&once, init);
    struct exe_info e = {0, 0};
    dl_iterate_phdr(exe_cb, &e);
    if (!e.ok) {
        __android_log_print(ANDROID_LOG_WARN, TAG, "HAL diverso da quello previsto: vtable non toccata");
        return;
    }
    uintptr_t b = e.base;
    for (size_t i = 0; i < 3; i++) {
        uintptr_t *d = (uintptr_t *)(b + kSlots[i]), *t = (uintptr_t *)(b + kThunkSlots[i]);
        if (d[0] != b + ADDR_TRANSFER || d[1] != b + ADDR_REFINE_NOP ||
            t[0] != b + ADDR_TRANSFER_THUNK || t[1] != b + ADDR_REFINE_NOP) {
            __android_log_print(ANDROID_LOG_WARN, TAG, "vtable %zu inattesa: non toccata", i);
            return;
        }
    }
    orig_transfer = (transfer_t)(b + ADDR_TRANSFER);
    orig_refine = (refine_t)(b + ADDR_REFINE_NOP);
    alsa_refine = (refine_t)(b + ADDR_REFINE_ALSA);
    alsa_transfer = (transfer_t)(b + ADDR_TRANSFER_ALSA);
    p_avail_write = (avail_write_t)dlsym(RTLD_DEFAULT, "_ZN7android8MonoPipe16availableToWriteEv");
    if (!p_avail_write) __android_log_print(ANDROID_LOG_WARN, TAG, "MonoPipe::availableToWrite non trovata: ritmo come prima");
    long pg = sysconf(_SC_PAGESIZE);
    for (size_t i = 0; i < 6; i++) {
        uintptr_t *slot = (uintptr_t *)(b + (i < 3 ? kSlots[i] : kThunkSlots[i - 3]));
        uintptr_t start = (uintptr_t)slot & ~(uintptr_t)(pg - 1);
        size_t len = ((uintptr_t)(slot + 2) - start + pg - 1) & ~(size_t)(pg - 1);
        if (mprotect((void *)start, len, PROT_READ | PROT_WRITE) != 0) {
            __android_log_print(ANDROID_LOG_ERROR, TAG, "mprotect fallita: vtable non toccata");
            return;
        }
        slot[0] = i < 3 ? (uintptr_t)my_transfer : (uintptr_t)my_transfer_thunk;
        slot[1] = i < 3 ? (uintptr_t)my_refine : (uintptr_t)my_refine_thunk;
        mprotect((void *)start, len, PROT_READ);
    }
    __android_log_print(ANDROID_LOG_INFO, TAG, "StreamPrimary: posizione da ALSA, ritmo dato dalla scheda audio");
}
