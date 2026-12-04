// gbos-cap: registrazione minima da un PCM ALSA (ioctl diretti, niente tinyalsa: sul tablet c'è solo tinyplay).
//   gbos-cap <card> <device> <canali> <frequenza> <secondi> <uscita.wav>
// Formato S16_LE interleaved. Serve per le prove del microfono.
// Compilazione: aarch64-linux-android34-clang -O2 -o gbos-cap gbos-cap.c
#include <fcntl.h>
#include <sound/asound.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <unistd.h>

static void mask_set(struct snd_pcm_hw_params *p, int n, unsigned bit)
{
	struct snd_mask *m = &p->masks[n - SNDRV_PCM_HW_PARAM_FIRST_MASK];
	memset(m, 0, sizeof(*m));
	m->bits[bit >> 5] |= 1u << (bit & 31);
}

static void interval_set(struct snd_pcm_hw_params *p, int n, unsigned v)
{
	struct snd_interval *i = &p->intervals[n - SNDRV_PCM_HW_PARAM_FIRST_INTERVAL];
	memset(i, 0, sizeof(*i));
	i->min = i->max = v;
	i->integer = 1;
}

static void put32(FILE *f, uint32_t v) { fwrite(&v, 4, 1, f); }
static void put16(FILE *f, uint16_t v) { fwrite(&v, 2, 1, f); }

int main(int argc, char **argv)
{
	if (argc < 7) {
		fprintf(stderr, "uso: gbos-cap <card> <device> <canali> <frequenza> <secondi> <uscita.wav>\n");
		return 2;
	}
	unsigned ch = atoi(argv[3]), rate = atoi(argv[4]), secs = atoi(argv[5]);
	char node[64];
	snprintf(node, sizeof(node), "/dev/snd/pcmC%sD%sc", argv[1], argv[2]);
	int fd = open(node, O_RDWR);
	if (fd < 0) {
		perror(node);
		return 1;
	}
	struct snd_pcm_hw_params p;
	memset(&p, 0, sizeof(p));
	for (int n = 0; n <= SNDRV_PCM_HW_PARAM_LAST_MASK - SNDRV_PCM_HW_PARAM_FIRST_MASK; n++)
		memset(&p.masks[n], 0xff, sizeof(p.masks[n]));
	for (int n = 0; n <= SNDRV_PCM_HW_PARAM_LAST_INTERVAL - SNDRV_PCM_HW_PARAM_FIRST_INTERVAL; n++) {
		p.intervals[n].min = 0;
		p.intervals[n].max = ~0u;
	}
	p.rmask = ~0u;
	mask_set(&p, SNDRV_PCM_HW_PARAM_ACCESS, SNDRV_PCM_ACCESS_RW_INTERLEAVED);
	/* GBOS_CAP_FMT=24: S24_LE (nel file restano 16 bit: si salvano i 16 bit alti) */
	int s24 = getenv("GBOS_CAP_FMT") && atoi(getenv("GBOS_CAP_FMT")) == 24;
	mask_set(&p, SNDRV_PCM_HW_PARAM_FORMAT, s24 ? SNDRV_PCM_FORMAT_S24_LE : SNDRV_PCM_FORMAT_S16_LE);
	mask_set(&p, SNDRV_PCM_HW_PARAM_SUBFORMAT, SNDRV_PCM_SUBFORMAT_STD);
	interval_set(&p, SNDRV_PCM_HW_PARAM_CHANNELS, ch);
	interval_set(&p, SNDRV_PCM_HW_PARAM_RATE, rate);
	unsigned psize = getenv("GBOS_CAP_PERIOD") ? atoi(getenv("GBOS_CAP_PERIOD")) : rate / 50;	/* 20 ms */
	unsigned pcount = getenv("GBOS_CAP_PERIODS") ? atoi(getenv("GBOS_CAP_PERIODS")) : 4;
	interval_set(&p, SNDRV_PCM_HW_PARAM_PERIOD_SIZE, psize);
	interval_set(&p, SNDRV_PCM_HW_PARAM_PERIODS, pcount);
	if (ioctl(fd, SNDRV_PCM_IOCTL_HW_PARAMS, &p) < 0) {
		perror("HW_PARAMS");
		return 1;
	}
	for (int n = getenv("GBOS_CAP_PREPARE") ? atoi(getenv("GBOS_CAP_PREPARE")) : 1; n > 0; n--)
		if (ioctl(fd, SNDRV_PCM_IOCTL_PREPARE) < 0) {
			perror("PREPARE");
			return 1;
		}
	FILE *f = fopen(argv[6], "wb");
	if (!f) {
		perror(argv[6]);
		return 1;
	}
	uint32_t total = rate * secs, bytes = total * ch * 2;
	fwrite("RIFF", 1, 4, f); put32(f, 36 + bytes); fwrite("WAVEfmt ", 1, 8, f);
	put32(f, 16); put16(f, 1); put16(f, ch); put32(f, rate); put32(f, rate * ch * 2); put16(f, ch * 2); put16(f, 16);
	fwrite("data", 1, 4, f); put32(f, bytes);
	unsigned frames = getenv("GBOS_CAP_READ") ? atoi(getenv("GBOS_CAP_READ")) : psize;
	int16_t *buf = malloc(frames * ch * 4 + 16);
	uint32_t got = 0;
	int errs = 0;
	if (!getenv("GBOS_CAP_NOSTART") && ioctl(fd, SNDRV_PCM_IOCTL_START) < 0)
		perror("START (si avvia alla prima lettura)");
	while (got < total) {
		struct snd_xferi x = { 0, buf, frames };
		if (ioctl(fd, SNDRV_PCM_IOCTL_READI_FRAMES, &x) < 0) {
			perror("READI");
			if (++errs > 20)
				return 1;
			ioctl(fd, SNDRV_PCM_IOCTL_PREPARE);
			continue;
		}
		if (s24) {	/* S24_LE in 32 bit -> 16 bit */
			int32_t *w = (int32_t *)buf;
			for (unsigned k = 0; k < x.result * ch; k++)
				buf[k] = (int16_t)(w[k] >> 8);
		}
		fwrite(buf, ch * 2, x.result, f);
		got += x.result;
	}
	fclose(f);
	ioctl(fd, SNDRV_PCM_IOCTL_DROP);
	close(fd);
	printf("%u fotogrammi -> %s\n", got, argv[6]);
	return 0;
}
