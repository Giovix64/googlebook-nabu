// gbos-ssc: client minimo per i sensori Qualcomm (Snapdragon Sensor Core) di SLPI, senza librerie.
//
// Il DSP dei sensori pubblica il servizio QMI 400 (0x190) via QRTR (serve hexagonrpcd per farlo partire). Le
// richieste sono messaggi QMI "Control" (0x20) con dentro un protobuf SscClientRequest; le risposte dei sensori
// arrivano come indicazioni QMI 0x21/0x22 con un protobuf SscClientResponse. Formati da libssc (Dylan Van Assche,
// data/ssc-*.proto e mocking/): SUID del sensore di ricerca 0xABAB..., 512 = cerca un data_type, 768 = risposta,
// 513 = stream continuo (sample_rate), 514 = report "on change", 10 = disattiva, 1025 = misura (float + accuratezza).
//
//   gbos-ssc test [tipo] [n]  stampa n misure (tipo: accel = x y z in m/s², ambient_light = lux, ...)
//   gbos-ssc service          servizio: rotazione automatica (files/ota/autorotate = 1) e luminosità automatica
//                             (files/ota/autobrightness = 1), ognuna accende il suo sensore solo quando serve
//   gbos-ssc rotate           come "service" (nome della 0.4.16)
//
// Compilazione: aarch64-linux-gnu-gcc -static -O2 -o gbos-ssc gbos-ssc.c -lm
#include <glob.h>
#include <linux/qrtr.h>
#include <math.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <sys/time.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>

#ifndef AF_QIPCRTR
#define AF_QIPCRTR 42
#endif

#define SSC_SERVICE 400
#define QMI_CONTROL 0x20
#define QMI_REPORT_SMALL 0x21
#define QMI_REPORT_LARGE 0x22
#define SUID_MAGIC 0xABABABABABABABABULL
#define MSG_SUID_REQ 512
#define MSG_SUID_RESP 768
#define MSG_ENABLE_CONT 513
#define MSG_ENABLE_CHANGE 514
#define MSG_DISABLE 10
#define MSG_MEASURE 1025

typedef void (*sensor_cb)(const float *v, int n, int accuracy);
typedef struct {
  const char *type;          // data_type SSC
  uint64_t lo, hi;           // SUID trovato
  int found, on;
  sensor_cb cb;
} sensor;

static int sock = -1;
static struct sockaddr_qrtr ssc;
static uint16_t txn = 1;
static int verbose;
static sensor *searching;     // sensore di cui si aspetta la risposta 768

// ---------------------------------------------------------------- protobuf minimo
typedef struct { uint8_t b[512]; size_t n; } pb;
static void pb_byte(pb *p, uint8_t v) { if (p->n < sizeof(p->b)) p->b[p->n++] = v; }
static void pb_varint(pb *p, uint64_t v) { while (v >= 0x80) { pb_byte(p, (v & 0x7f) | 0x80); v >>= 7; } pb_byte(p, v); }
static void pb_tag(pb *p, int field, int wt) { pb_varint(p, (uint64_t)field << 3 | wt); }
static void pb_fixed64(pb *p, int f, uint64_t v) { pb_tag(p, f, 1); for (int i = 0; i < 8; i++) pb_byte(p, v >> (8 * i)); }
static void pb_fixed32(pb *p, int f, uint32_t v) { pb_tag(p, f, 5); for (int i = 0; i < 4; i++) pb_byte(p, v >> (8 * i)); }
static void pb_bytes(pb *p, int f, const void *d, size_t n) { pb_tag(p, f, 2); pb_varint(p, n); for (size_t i = 0; i < n; i++) pb_byte(p, ((const uint8_t *)d)[i]); }
static void pb_float(pb *p, int f, float v) { uint32_t u; memcpy(&u, &v, 4); pb_fixed32(p, f, u); }

// lettura: restituisce 0 alla fine, altrimenti field/wiretype e il valore (varint/fixed) o il blocco (len)
typedef struct { const uint8_t *p, *end; } rd;
static int rd_varint(rd *r, uint64_t *v) {
  *v = 0;
  for (int s = 0; r->p < r->end && s < 64; s += 7) { uint8_t c = *r->p++; *v |= (uint64_t)(c & 0x7f) << s; if (!(c & 0x80)) return 1; }
  return 0;
}
static int rd_next(rd *r, int *field, int *wt, uint64_t *v, const uint8_t **d, size_t *n) {
  uint64_t key;
  if (r->p >= r->end || !rd_varint(r, &key)) return 0;
  *field = key >> 3; *wt = key & 7;
  switch (*wt) {
    case 0: return rd_varint(r, v);
    case 1: if (r->end - r->p < 8) return 0; *v = 0; for (int i = 0; i < 8; i++) *v |= (uint64_t)r->p[i] << (8 * i); r->p += 8; return 1;
    case 5: if (r->end - r->p < 4) return 0; *v = 0; for (int i = 0; i < 4; i++) *v |= (uint64_t)r->p[i] << (8 * i); r->p += 4; return 1;
    case 2: { uint64_t l; if (!rd_varint(r, &l) || (uint64_t)(r->end - r->p) < l) return 0; *d = r->p; *n = l; r->p += l; return 1; }
  }
  return 0;
}

// ---------------------------------------------------------------- QRTR / QMI
static int ssc_lookup(void) {
  struct sockaddr_qrtr sq; socklen_t sl = sizeof(sq);
  struct qrtr_ctrl_pkt pkt;
  struct timeval tv = {1, 0};
  if (getsockname(sock, (void *)&sq, &sl)) return -1;
  sq.sq_port = QRTR_PORT_CTRL;
  memset(&pkt, 0, sizeof(pkt));
  pkt.cmd = QRTR_TYPE_NEW_LOOKUP;
  pkt.server.service = SSC_SERVICE;
  setsockopt(sock, SOL_SOCKET, SO_RCVTIMEO, &tv, sizeof(tv));
  if (sendto(sock, &pkt, sizeof(pkt), 0, (void *)&sq, sizeof(sq)) < 0) return -1;
  int found = 0;
  while (recv(sock, &pkt, sizeof(pkt), 0) == (ssize_t)sizeof(pkt)) {
    if (pkt.cmd != QRTR_TYPE_NEW_SERVER) continue;
    if (!pkt.server.service && !pkt.server.node && !pkt.server.port) break;
    if (pkt.server.service == SSC_SERVICE && !found) {
      memset(&ssc, 0, sizeof(ssc));
      ssc.sq_family = AF_QIPCRTR; ssc.sq_node = pkt.server.node; ssc.sq_port = pkt.server.port;
      found = 1;
    }
  }
  return found ? 0 : -1;
}

// invia un SscClientRequest al sensore uid
static int ssc_request(uint64_t lo, uint64_t hi, uint32_t msg_id, const pb *body, int suspend_mode) {
  pb uid = {0}, cfg = {0}, req = {0}, m = {0};
  pb_fixed64(&uid, 1, lo); pb_fixed64(&uid, 2, hi);
  pb_tag(&cfg, 1, 0); pb_varint(&cfg, 1);                  // processor = APSS
  pb_tag(&cfg, 2, 0); pb_varint(&cfg, suspend_mode);       // 0 = sveglia l'AP, 1 = no
  if (body && body->n) pb_bytes(&req, 2, body->b, body->n);
  pb_tag(&req, 3, 0); pb_varint(&req, 0);                  // is_passive = false
  pb_bytes(&m, 1, uid.b, uid.n);
  pb_fixed32(&m, 2, msg_id);
  pb_bytes(&m, 3, cfg.b, cfg.n);
  pb_bytes(&m, 4, req.b, req.n);
  uint8_t q[600]; size_t o = 7;
  q[o++] = 0x01; q[o++] = (m.n + 2) & 0xff; q[o++] = (m.n + 2) >> 8;     // TLV 0x01: dati (u16 len + protobuf)
  q[o++] = m.n & 0xff; q[o++] = m.n >> 8; memcpy(q + o, m.b, m.n); o += m.n;
  q[o++] = 0x10; q[o++] = 1; q[o++] = 0; q[o++] = 1;                       // TLV 0x10: report "large"
  q[0] = 0; q[1] = txn & 0xff; q[2] = txn >> 8; txn++;
  q[3] = QMI_CONTROL & 0xff; q[4] = QMI_CONTROL >> 8; q[5] = (o - 7) & 0xff; q[6] = (o - 7) >> 8;
  return sendto(sock, q, o, 0, (void *)&ssc, sizeof(ssc)) < 0 ? -1 : 0;
}

// decodifica un SscClientResponse: risposte della ricerca (768) e misure (1025) del sensore giusto
static sensor *all[4]; static int nall;
static void ssc_parse(const uint8_t *d, size_t n) {
  rd r = {d, d + n}; int f, wt; uint64_t v; const uint8_t *s; size_t sn;
  uint64_t lo = 0, hi = 0;
  while (rd_next(&r, &f, &wt, &v, &s, &sn)) {
    if (f == 1 && wt == 2) {                                // uid del mittente
      rd u = {s, s + sn}; int f2, w2; uint64_t v2; const uint8_t *s2; size_t n2;
      while (rd_next(&u, &f2, &w2, &v2, &s2, &n2)) { if (f2 == 1) lo = v2; else if (f2 == 2) hi = v2; }
    } else if (f == 2 && wt == 2) {                         // corpo: msg_id, timestamp, msg
      rd b = {s, s + sn}; int f2, w2; uint64_t v2; const uint8_t *m = NULL, *s2; size_t mn = 0, n2; uint32_t id = 0;
      while (rd_next(&b, &f2, &w2, &v2, &s2, &n2)) { if (f2 == 1) id = v2; else if (f2 == 3 && w2 == 2) { m = s2; mn = n2; } }
      if (verbose) fprintf(stderr, "msg %u da %016llx %016llx (%zu byte)\n", id, (unsigned long long)lo, (unsigned long long)hi, mn);
      if (id == MSG_SUID_RESP && m && searching && !searching->found && lo == SUID_MAGIC) {   // SscSuidResponse
        rd x = {m, m + mn}; int f3, w3; uint64_t v3; const uint8_t *s3; size_t n3;
        while (rd_next(&x, &f3, &w3, &v3, &s3, &n3)) if (f3 == 2 && w3 == 2) {
          rd u = {s3, s3 + n3}; int f4, w4; uint64_t v4; const uint8_t *s4; size_t n4;
          while (rd_next(&u, &f4, &w4, &v4, &s4, &n4)) { if (f4 == 1) searching->lo = v4; else if (f4 == 2) searching->hi = v4; }
          searching->found = 1; break;
        }
      } else if (id == MSG_MEASURE && m) {
        for (int i = 0; i < nall; i++) {
          sensor *x = all[i];
          if (!x->found || !x->on || !x->cb || x->lo != lo || x->hi != hi) continue;
          float a[8] = {0}; int na = 0, acc = 0;
          rd y = {m, m + mn}; int f3, w3; uint64_t v3; const uint8_t *s3; size_t n3;
          while (rd_next(&y, &f3, &w3, &v3, &s3, &n3)) {
            if (f3 == 1 && w3 == 5 && na < 8) { uint32_t u = v3; memcpy(&a[na++], &u, 4); }
            else if (f3 == 1 && w3 == 2) for (size_t k = 0; k + 4 <= n3 && na < 8; k += 4) memcpy(&a[na++], s3 + k, 4);
            else if (f3 == 2) acc = v3;
          }
          if (na > 0) x->cb(a, na, acc);
        }
      }
    }
  }
}

// riceve un messaggio QMI (timeout in ms); le indicazioni passano a ssc_parse
static int ssc_recv(int timeout_ms) {
  struct timeval tv = {timeout_ms / 1000, (timeout_ms % 1000) * 1000};
  setsockopt(sock, SOL_SOCKET, SO_RCVTIMEO, &tv, sizeof(tv));
  uint8_t q[8192]; struct sockaddr_qrtr from; socklen_t fl = sizeof(from);
  ssize_t n = recvfrom(sock, q, sizeof(q), 0, (void *)&from, &fl);
  if (n < 7) return n < 0 ? -1 : 0;
  int type = q[0], msg = q[3] | q[4] << 8;
  size_t o = 7, end = 7 + (q[5] | q[6] << 8); if (end > (size_t)n) end = n;
  while (o + 3 <= end) {
    int t = q[o]; size_t l = q[o + 1] | q[o + 2] << 8; const uint8_t *v = q + o + 3; o += 3 + l;
    if (o > end) break;
    if (type == 2 && t == 0x02 && l >= 4 && (v[0] | v[1] << 8)) fprintf(stderr, "QMI: errore %d\n", v[2] | v[3] << 8);
    if (type == 4 && (msg == QMI_REPORT_SMALL || msg == QMI_REPORT_LARGE) && t == 0x02 && l >= 2) ssc_parse(v + 2, l - 2);
  }
  return 1;
}

static int ssc_connect(void) {
  sock = socket(AF_QIPCRTR, SOCK_DGRAM, 0);
  if (sock < 0) { perror("socket(AF_QIPCRTR)"); return -1; }
  if (ssc_lookup()) { fprintf(stderr, "servizio dei sensori (QMI 400) non trovato\n"); close(sock); sock = -1; return -1; }
  return 0;
}

static void ssc_close(void) { if (sock >= 0) close(sock); sock = -1; for (int i = 0; i < nall; i++) all[i]->found = all[i]->on = 0; }

static int sensor_find(sensor *x) {
  if (x->found) return 0;
  searching = x;
  for (int t = 0; t < 3 && !x->found; t++) {
    pb b = {0};
    pb_bytes(&b, 1, x->type, strlen(x->type));
    pb_tag(&b, 3, 0); pb_varint(&b, 1);                    // only_default_values
    ssc_request(SUID_MAGIC, SUID_MAGIC, MSG_SUID_REQ, &b, 0);
    for (int i = 0; i < 20 && !x->found; i++) ssc_recv(100);
  }
  searching = NULL;
  if (!x->found) fprintf(stderr, "sensore %s non trovato\n", x->type);
  return x->found ? 0 : -1;
}

// continuo a "rate" Hz (accelerometro) oppure solo ai cambiamenti (luce); senza svegliare l'AP in sospensione
static int sensor_on(sensor *x, float rate) {
  if (x->on) return 0;
  if (sensor_find(x)) return -1;
  x->on = 1;
  if (rate > 0) { pb b = {0}; pb_float(&b, 1, rate); ssc_request(x->lo, x->hi, MSG_ENABLE_CONT, &b, 1); }
  else ssc_request(x->lo, x->hi, MSG_ENABLE_CHANGE, NULL, 1);
  return 0;
}

static void sensor_off(sensor *x) { if (x->on) ssc_request(x->lo, x->hi, MSG_DISABLE, NULL, 1); x->on = 0; }

static void run(const char *const argv[]) {   // esegue un comando di sistema con timeout e lo aspetta
  pid_t p = fork();
  if (p == 0) { execv(argv[0], (char *const *)argv); _exit(127); }
  if (p > 0) waitpid(p, NULL, 0);
}

static int flag_on(const char *name) {        // files/ota/<name> = 1 in una qualsiasi app Device helper
  char pat[160]; glob_t g; int on = 0;
  snprintf(pat, sizeof(pat), "/data/media/*/Android/data/com.gbos.*/files/ota/%s", name);
  if (glob(pat, 0, NULL, &g) == 0) {
    for (size_t i = 0; i < g.gl_pathc; i++) { FILE *f = fopen(g.gl_pathv[i], "r"); if (f) { on |= fgetc(f) == '1'; fclose(f); } }
    globfree(&g);
  }
  return on;
}

// ---------------------------------------------------------------- rotazione
// La gravità (x, y) nel piano dello schermo dice quale lato è in basso. Si cambia rotazione solo se l'angolo è
// ben dentro un quadrante (±30° dal centro), il tablet non è quasi piatto e la posizione resta stabile ~0,6 s.
// GBOS_SSC_MAP = rotazione Android per gravità su +y, -x, -y, +x (default 0321, verificato: +x = rotazione 1).
static int cur_rot = -1, cand = -1, cand_n;
static char rmap[5] = "0321";
static void rotate_cb(const float *v, int n, int acc) {
  if (n < 3) return;
  float x = v[0], y = v[1], z = v[2];
  float g = sqrtf(x * x + y * y + z * z), xy = sqrtf(x * x + y * y);
  if (g < 5 || xy < 0.5f * g) { cand_n = 0; return; }       // piatto o in movimento: non decidere
  float ang = atan2f(-x, y) * 180 / M_PI;                    // 0 = gravità su +y
  if (ang < 0) ang += 360;
  int q = (int)((ang + 45) / 90) % 4;
  float off = fabsf(ang - q * 90); if (off > 180) off = 360 - off;
  if (off > 30) return;
  int r = rmap[q] - '0';
  if (r == cand) cand_n++; else { cand = r; cand_n = 1; }
  if (cand_n >= 3 && r != cur_rot) {
    char rv[2] = {(char)('0' + r), 0};
    const char *const a[] = {"/system/bin/timeout", "5", "/system/bin/cmd", "settings", "put", "system", "user_rotation", rv, NULL};
    run(a); cur_rot = r;
  }
}

// ---------------------------------------------------------------- luminosità automatica
// Lux -> luminosità con la stessa curva della configurazione del display di Googlebook (mBrightnessLevelsLuxMap),
// interpolata in log(lux). Media esponenziale (~2 s) per non seguire ombre e riflessi; si cambia solo per
// differenze di almeno il 6% e a schermo acceso (retroilluminazione > 0). La barra manuale resta libera finché
// la luce non cambia di nuovo.
static const float LUX[] = {0, 1, 10, 50, 100, 500, 1000, 3000, 5000, 10000, 20000};
static const float BRI[] = {0.035f, 0.055f, 0.094f, 0.154f, 0.232f, 0.311f, 0.390f, 0.547f, 0.705f, 0.862f, 1.0f};
static float lux_avg = -1, last_set = -1;
static time_t last_change;
static float lux_to_brightness(float lux) {
  if (lux <= LUX[0]) return BRI[0];
  for (int i = 1; i < (int)(sizeof(LUX) / sizeof(LUX[0])); i++) if (lux <= LUX[i]) {
    float a = logf(1 + LUX[i - 1]), b = logf(1 + LUX[i]), t = (logf(1 + lux) - a) / (b - a);
    return BRI[i - 1] + t * (BRI[i] - BRI[i - 1]);
  }
  return 1.0f;
}
static int screen_on(void) {
  FILE *f = fopen("/sys/class/backlight/ktz8866-backlight/brightness", "r"); int b = 1;
  if (f) { if (fscanf(f, "%d", &b) != 1) b = 1; fclose(f); }
  return b > 0;
}
static void brightness_apply(void) {
  if (lux_avg < 0 || !screen_on()) return;
  float b = lux_to_brightness(lux_avg);
  if (last_set >= 0 && fabsf(b - last_set) < 0.06f * last_set + 0.005f) return;
  if (time(NULL) - last_change < 2) return;
  char bv[16]; snprintf(bv, sizeof(bv), "%.3f", b);
  const char *const a[] = {"/system/bin/timeout", "5", "/system/bin/cmd", "display", "set-brightness", bv, NULL};
  run(a); last_set = b; last_change = time(NULL);
  if (verbose) fprintf(stderr, "lux %.1f -> luminosità %s\n", lux_avg, bv);
}
static void light_cb(const float *v, int n, int acc) {
  if (n < 1 || v[0] < 0) return;
  lux_avg = lux_avg < 0 ? v[0] : lux_avg + 0.4f * (v[0] - lux_avg);
  brightness_apply();
}

// ---------------------------------------------------------------- main
static sensor accel = {"accel", 0, 0, 0, 0, rotate_cb}, light = {"ambient_light", 0, 0, 0, 0, light_cb};
static int printed;
static void print_cb(const float *v, int n, int acc) {
  for (int i = 0; i < n; i++) printf("%9.2f", v[i]);
  printf("  acc=%d\n", acc); fflush(stdout); printed++;
}

int main(int argc, char **argv) {
  verbose = getenv("GBOS_SSC_DEBUG") != NULL;
  const char *m = getenv("GBOS_SSC_MAP"); if (m && strlen(m) == 4) memcpy(rmap, m, 4);
  all[nall++] = &accel; all[nall++] = &light;
  if (argc >= 2 && !strcmp(argv[1], "test")) {
    const char *type = argc >= 3 && !atoi(argv[2]) ? argv[2] : "accel";
    int wanted = atoi(argv[argc - 1]) > 0 ? atoi(argv[argc - 1]) : 20;
    sensor t = {type, 0, 0, 0, 0, print_cb};
    all[0] = &t; nall = 1;
    if (ssc_connect() || sensor_find(&t)) return 1;
    printf("%s: %016llx %016llx\n", type, (unsigned long long)t.lo, (unsigned long long)t.hi);
    sensor_on(&t, strcmp(type, "accel") ? 0 : 5);
    time_t t0 = time(NULL);
    while (printed < wanted && time(NULL) - t0 < wanted + 10) ssc_recv(500);
    sensor_off(&t);
    return printed ? 0 : 1;
  }
  if (argc >= 2 && (!strcmp(argv[1], "service") || !strcmp(argv[1], "rotate"))) {
    for (;;) {
      int want_rot = flag_on("autorotate"), want_light = flag_on("autobrightness");
      if (!want_rot && !want_light) { sleep(3); continue; }
      if (sock < 0 && ssc_connect()) { sleep(10); continue; }
      if (want_rot && !accel.on) {
        if (sensor_on(&accel, 5) == 0) {
          cur_rot = -1; cand = -1;
          // user_rotation vale solo con la rotazione automatica di Android spenta (non c'è un sensore per lei)
          const char *const a[] = {"/system/bin/timeout", "5", "/system/bin/cmd", "settings", "put", "system", "accelerometer_rotation", "0", NULL};
          run(a);
        }
      } else if (!want_rot && accel.on) sensor_off(&accel);
      if (want_light && !light.on) { if (sensor_on(&light, 0) == 0) { lux_avg = -1; last_set = -1; } }
      else if (!want_light && light.on) sensor_off(&light);
      if ((want_rot && !accel.found) || (want_light && !light.found)) { ssc_close(); sleep(10); continue; }
      time_t until = time(NULL) + 3;                        // si ricontrollano le scelte ogni 3 s
      while (time(NULL) < until) {
        ssc_recv(1000);
        if (light.on) brightness_apply();                   // anche senza nuove misure (schermo riacceso)
      }
    }
  }
  fprintf(stderr, "uso: gbos-ssc test [tipo] [n] | service\n");
  return 2;
}
