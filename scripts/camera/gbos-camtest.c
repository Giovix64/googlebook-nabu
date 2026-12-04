// gbos-camtest: cattura di prova di un fotogramma grezzo (Bayer) dalle fotocamere del Pad 5 via CAMSS, senza
// librerie (niente media-ctl/v4l2-ctl su Android).
//
// Pipeline "RDI" (dati grezzi, nessuna elaborazione): sensore -> msm_csiphyN -> msm_csid0 -> msm_vfe0_rdi0 ->
// msm_vfe0_video0. Il formato del sensore si propaga a tutti i pad; il nodo video riceve il Bayer a 10 bit
// "MIPI packed" (4 pixel in 5 byte).
//
//   gbos-camtest rear|front <file.raw> [fotogrammi]     salva l'ultimo fotogramma e stampa formato e statistiche
//
// Compilazione: aarch64-linux-gnu-gcc -static -O2 -o gbos-camtest gbos-camtest.c
#include <dirent.h>
#include <errno.h>
#include <fcntl.h>
#include <linux/media.h>
#include <linux/v4l2-subdev.h>
#include <linux/videodev2.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/mman.h>
#include <unistd.h>

static int media = -1;

// entità del grafo per nome
static int entity_id(const char *name) {
  struct media_entity_desc e;
  memset(&e, 0, sizeof(e));
  e.id = MEDIA_ENT_ID_FLAG_NEXT;
  while (ioctl(media, MEDIA_IOC_ENUM_ENTITIES, &e) == 0) {
    if (!strcmp(e.name, name)) return e.id;
    e.id |= MEDIA_ENT_ID_FLAG_NEXT;
  }
  return -1;
}

static void link_disable(const char *src, int spad, const char *sink, int kpad) {
  struct media_link_desc l;
  memset(&l, 0, sizeof(l));
  l.source.entity = entity_id(src); l.source.index = spad;
  l.sink.entity = entity_id(sink); l.sink.index = kpad;
  if ((int)l.source.entity >= 0 && (int)l.sink.entity >= 0) ioctl(media, MEDIA_IOC_SETUP_LINK, &l);
}

static int link_enable(const char *src, int spad, const char *sink, int kpad) {
  struct media_link_desc l;
  memset(&l, 0, sizeof(l));
  l.source.entity = entity_id(src); l.source.index = spad;
  l.sink.entity = entity_id(sink); l.sink.index = kpad;
  l.flags = MEDIA_LNK_FL_ENABLED;
  if ((int)l.source.entity < 0 || (int)l.sink.entity < 0) { fprintf(stderr, "entità mancante: %s / %s\n", src, sink); return -1; }
  if (ioctl(media, MEDIA_IOC_SETUP_LINK, &l)) { fprintf(stderr, "link %s:%d -> %s:%d: %s\n", src, spad, sink, kpad, strerror(errno)); return -1; }
  return 0;
}

// /dev/v4l-subdevN o /dev/videoN per nome (da /sys/class/video4linux/*/name)
static int open_node(const char *name) {
  DIR *d = opendir("/sys/class/video4linux"); struct dirent *de; char p[256], n[64];
  if (!d) return -1;
  while ((de = readdir(d))) {
    if (de->d_name[0] == '.') continue;
    snprintf(p, sizeof(p), "/sys/class/video4linux/%s/name", de->d_name);
    FILE *f = fopen(p, "r"); if (!f) continue;
    if (fgets(n, sizeof(n), f)) { n[strcspn(n, "\n")] = 0; if (!strcmp(n, name)) { fclose(f); snprintf(p, sizeof(p), "/dev/%s", de->d_name); closedir(d); return open(p, O_RDWR); } }
    fclose(f);
  }
  closedir(d); return -1;
}

static int set_fmt(const char *name, int pad, struct v4l2_mbus_framefmt *mf) {
  int fd = open_node(name); struct v4l2_subdev_format f;
  if (fd < 0) { fprintf(stderr, "nodo %s non trovato\n", name); return -1; }
  memset(&f, 0, sizeof(f)); f.which = V4L2_SUBDEV_FORMAT_ACTIVE; f.pad = pad; f.format = *mf;
  int r = ioctl(fd, VIDIOC_SUBDEV_S_FMT, &f);
  if (r) fprintf(stderr, "S_FMT %s:%d: %s\n", name, pad, strerror(errno));
  else printf("%s:%d -> %ux%u codice 0x%04x\n", name, pad, f.format.width, f.format.height, f.format.code);
  close(fd); return r;
}

static uint32_t pix_for(uint32_t code) {
  switch (code) {
    case MEDIA_BUS_FMT_SBGGR10_1X10: return V4L2_PIX_FMT_SBGGR10P;
    case MEDIA_BUS_FMT_SGBRG10_1X10: return V4L2_PIX_FMT_SGBRG10P;
    case MEDIA_BUS_FMT_SGRBG10_1X10: return V4L2_PIX_FMT_SGRBG10P;
    case MEDIA_BUS_FMT_SRGGB10_1X10: return V4L2_PIX_FMT_SRGGB10P;
    case MEDIA_BUS_FMT_SBGGR8_1X8: return V4L2_PIX_FMT_SBGGR8;
    case MEDIA_BUS_FMT_SGRBG8_1X8: return V4L2_PIX_FMT_SGRBG8;
  }
  return 0;
}

int main(int argc, char **argv) {
  if (argc < 3 || (strcmp(argv[1], "rear") && strcmp(argv[1], "front"))) {
    fprintf(stderr, "uso: gbos-camtest rear|front <file.raw> [fotogrammi]\n"); return 2;
  }
  int rear = !strcmp(argv[1], "rear"), nframes = argc > 3 ? atoi(argv[3]) : 15;
  const char *sensor = rear ? "ov13b10 4-0010" : "ov8856 5-0010", *phy = rear ? "msm_csiphy0" : "msm_csiphy1";
  media = open("/dev/media0", O_RDWR);
  if (media < 0) { perror("/dev/media0"); return 1; }

  // collegamenti: il sensore -> csiphy è fisso (dal device tree), il resto si abilita
  // un solo CSIPHY alla volta verso csid0: si stacca quello della fotocamera usata prima
  for (int i = 0; i < 4; i++) { char n[16]; snprintf(n, sizeof(n), "msm_csiphy%d", i); link_disable(n, 1, "msm_csid0", 0); }
  if (link_enable(phy, 1, "msm_csid0", 0) || link_enable("msm_csid0", 1, "msm_vfe0_rdi0", 0)) return 1;

  // formato attuale del sensore, propagato lungo la catena
  int sfd = open_node(sensor); struct v4l2_subdev_format sf;
  if (sfd < 0) { fprintf(stderr, "sensore %s non trovato\n", sensor); return 1; }
  memset(&sf, 0, sizeof(sf)); sf.which = V4L2_SUBDEV_FORMAT_ACTIVE; sf.pad = 0;
  if (ioctl(sfd, VIDIOC_SUBDEV_G_FMT, &sf)) { perror("G_FMT sensore"); return 1; }
  printf("sensore %s: %ux%u codice 0x%04x\n", sensor, sf.format.width, sf.format.height, sf.format.code);
  struct v4l2_mbus_framefmt mf = sf.format;
  if (set_fmt(phy, 0, &mf) || set_fmt("msm_csid0", 0, &mf) || set_fmt("msm_csid0", 1, &mf) || set_fmt("msm_vfe0_rdi0", 0, &mf)) return 1;

  // nodo video: Bayer 10 bit compattato
  int vfd = open_node("msm_vfe0_video0");
  if (vfd < 0) { fprintf(stderr, "msm_vfe0_video0 non trovato\n"); return 1; }
  struct v4l2_format vf; memset(&vf, 0, sizeof(vf));
  vf.type = V4L2_BUF_TYPE_VIDEO_CAPTURE_MPLANE;
  vf.fmt.pix_mp.width = mf.width; vf.fmt.pix_mp.height = mf.height;
  vf.fmt.pix_mp.pixelformat = pix_for(mf.code); vf.fmt.pix_mp.num_planes = 1; vf.fmt.pix_mp.field = V4L2_FIELD_NONE;
  if (ioctl(vfd, VIDIOC_S_FMT, &vf)) { perror("S_FMT video"); return 1; }
  uint32_t pf = vf.fmt.pix_mp.pixelformat, bpl = vf.fmt.pix_mp.plane_fmt[0].bytesperline, size = vf.fmt.pix_mp.plane_fmt[0].sizeimage;
  printf("video: %ux%u %.4s bytesperline=%u sizeimage=%u\n", vf.fmt.pix_mp.width, vf.fmt.pix_mp.height, (char *)&pf, bpl, size);

  struct v4l2_requestbuffers rb; memset(&rb, 0, sizeof(rb));
  rb.count = 4; rb.type = V4L2_BUF_TYPE_VIDEO_CAPTURE_MPLANE; rb.memory = V4L2_MEMORY_MMAP;
  if (ioctl(vfd, VIDIOC_REQBUFS, &rb)) { perror("REQBUFS"); return 1; }
  void *mem[8];
  for (unsigned i = 0; i < rb.count && i < 8; i++) {
    struct v4l2_buffer b; struct v4l2_plane pl; memset(&b, 0, sizeof(b)); memset(&pl, 0, sizeof(pl));
    b.type = rb.type; b.memory = V4L2_MEMORY_MMAP; b.index = i; b.m.planes = &pl; b.length = 1;
    if (ioctl(vfd, VIDIOC_QUERYBUF, &b)) { perror("QUERYBUF"); return 1; }
    mem[i] = mmap(NULL, pl.length, PROT_READ | PROT_WRITE, MAP_SHARED, vfd, pl.m.mem_offset);
    if (mem[i] == MAP_FAILED) { perror("mmap"); return 1; }
    if (ioctl(vfd, VIDIOC_QBUF, &b)) { perror("QBUF"); return 1; }
  }
  int type = rb.type;
  if (ioctl(vfd, VIDIOC_STREAMON, &type)) { perror("STREAMON"); return 1; }
  int got = 0;
  for (int k = 0; k < nframes; k++) {
    fd_set fs; FD_ZERO(&fs); FD_SET(vfd, &fs); struct timeval tv = {3, 0};
    if (select(vfd + 1, &fs, NULL, NULL, &tv) <= 0) { fprintf(stderr, "nessun fotogramma entro 3 s (fotogramma %d)\n", k); break; }
    struct v4l2_buffer b; struct v4l2_plane pl; memset(&b, 0, sizeof(b)); memset(&pl, 0, sizeof(pl));
    b.type = rb.type; b.memory = V4L2_MEMORY_MMAP; b.m.planes = &pl; b.length = 1;
    if (ioctl(vfd, VIDIOC_DQBUF, &b)) { perror("DQBUF"); break; }
    got++;
    if (k == nframes - 1) {
      FILE *o = fopen(argv[2], "wb"); fwrite(mem[b.index], 1, pl.bytesused, o); fclose(o);
      // statistica: media dei primi byte (in un'immagine grezza a 10 bit compattata, valori alti = scena chiara)
      unsigned long long s = 0; const uint8_t *p = mem[b.index];
      for (uint32_t i = 0; i < pl.bytesused; i += 5) s += p[i];
      printf("fotogramma %d: %u byte, media %.1f, sequenza %u -> %s\n", got, pl.bytesused, (double)s / (pl.bytesused / 5 + 1), b.sequence, argv[2]);
    }
    ioctl(vfd, VIDIOC_QBUF, &b);
  }
  ioctl(vfd, VIDIOC_STREAMOFF, &type);
  printf("fotogrammi ricevuti: %d (%ux%u, %.4s, bytesperline %u)\n", got, mf.width, mf.height, (char *)&pf, bpl);
  return got ? 0 : 1;
}
