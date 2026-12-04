// gbos-uvcd: fotocamere del Pad 5 (libcamera, ISP software) -> webcam USB virtuali (gadget UVC su dummy_hcd), così
// il provider fotocamere di Googlebook (solo webcam USB) le pubblica ad Android.
//
//   gbos-uvcd <front|rear>=<nodo gadget>[:<LxA>,<LxA>...] ...
//   es. gbos-uvcd front=/dev/video16:1280x720,1280x960,640x480 rear=/dev/video17
//       gbos-uvcd front=/dev/video16:960x1280,720x1280,480x640@270   (fotogrammi verticali, immagine ruotata)
//
// Un solo processo per tutte le fotocamere: libcamera (pipeline "simple") blocca il media device di CAMSS per
// processo, un secondo processo non potrebbe acquisire l'altra fotocamera. Le risoluzioni sono quelle dei frame del
// gadget, nello stesso ordine in cui gbos-uvc-gadget.sh li crea (bFrameIndex 1, 2, ...). Lato USB lo streaming è
// bulk (usb_f_uvcb): l'host (uvcvideo) negozia il formato con PROBE/COMMIT; al COMMIT si avvia la fotocamera alla
// risoluzione scelta e ogni fotogramma ABGR8888 diventa YUYV. La fotocamera è acquisita solo mentre lo stream è
// attivo (così l'altra può partire).
#include <libcamera/libcamera.h>

#include <linux/usb/ch9.h>
#include <linux/usb/g_uvc.h>
#include <linux/usb/video.h>
#include <linux/videodev2.h>

#include <algorithm>
#include <atomic>
#include <chrono>
#include <cmath>
#include <cstdio>
#include <cstring>
#include <dirent.h>
#include <endian.h>
#include <fcntl.h>
#include <map>
#include <memory>
#include <mutex>
#include <poll.h>
#include <string>
#include <sys/ioctl.h>
#include <sys/mman.h>
#include <thread>
#include <unistd.h>
#include <vector>

using namespace libcamera;

static const uint32_t kPayload = 32768;	/* = UVCB_PAYLOAD_SIZE del modulo usb_f_uvcb */
/*
 * libcamera è aperta solo mentre almeno una fotocamera è in uso. Con il CameraManager aperto la pipeline tiene aperti
 * il nodo video di CAMSS e i suoi sottodispositivi, e CAMSS tiene accesi VFE/CSID, i loro clock e il dominio
 * TITAN_TOP anche senza stream: batteria sprecata e, in sospensione (bus multimediale spento sotto un blocco ancora
 * alimentato), schermo che non si riaccende o reset del SoC al risveglio (0.4.19-0.4.21).
 */
static std::unique_ptr<CameraManager> cm;
static bool cmOpen()
{
	if (cm)
		return true;
	cm = std::make_unique<CameraManager>();
	if (cm->start()) {
		fprintf(stderr, "CameraManager non parte\n");
		cm.reset();
		return false;
	}
	return true;
}

struct Size2 { unsigned w, h; };

/* sottodispositivo V4L2 dal nome (es. "ov13b10", "cn3927"): /dev/v4l-subdevN, o "" */
static std::string findSubdev(const char *prefix)
{
	DIR *d = opendir("/sys/class/video4linux");
	if (!d)
		return "";
	std::string r;
	while (dirent *e = readdir(d)) {
		if (strncmp(e->d_name, "v4l-subdev", 10))
			continue;
		char buf[64] = "";
		FILE *f = fopen((std::string("/sys/class/video4linux/") + e->d_name + "/name").c_str(), "r");
		if (!f)
			continue;
		fgets(buf, sizeof(buf), f);
		fclose(f);
		if (!strncmp(buf, prefix, strlen(prefix))) {
			r = std::string("/dev/") + e->d_name;
			break;
		}
	}
	closedir(d);
	return r;
}

static int setCtrl(int fd, uint32_t id, int32_t val)
{
	v4l2_control c = { id, val };
	return ioctl(fd, VIDIOC_S_CTRL, &c);
}

/*
 * Messa a fuoco automatica a contrasto per la posteriore (motore cn3927, 0 = infinito ... 1023 = vicinissimo).
 * Nitidezza = somma dei salti di verde fra pixel vicini nel centro dell'immagine, divisa per la luminosità (così
 * l'esposizione automatica che cambia non la falsa). Scansione grossa 0..900, poi fine attorno al massimo; poi
 * sorveglianza: se la nitidezza cambia molto (inquadratura nuova) e l'immagine torna ferma, si rifà la scansione.
 * Il nodo del motore resta aperto durante lo stream (il driver lo alimenta solo così; alla chiusura parcheggia
 * l'obiettivo piano piano).
 */
class Autofocus
{
public:
	bool open()
	{
		std::string n = findSubdev("cn3927");
		fd = n.empty() ? -1 : ::open(n.c_str(), O_RDWR);
		state = Wait;
		frame = 0;
		stable = 0;
		lastLum = 0;
		if (fd >= 0)
			move(300);	/* posizione media finché non si misura */
		return fd >= 0;
	}
	void close()
	{
		if (fd >= 0)
			::close(fd);
		fd = -1;
	}
	void frameDone(const uint8_t *p, unsigned w, unsigned h, unsigned stride)
	{
		if (fd < 0)
			return;
		frame++;
		if (settle > 0) {
			settle--;
			return;
		}
		double lum;
		double m = sharpness(p, w, h, stride, &lum);
		switch (state) {
		case Wait:		/* esposizione automatica assestata (luminosità ferma), al massimo 3 s */
			stable = (lastLum > 0 && std::fabs(lum - lastLum) < lastLum * 0.03) ? stable + 1 : 0;
			lastLum = lum;
			if ((frame >= 10 && stable >= 5) || frame >= 90)
				startScan();
			break;
		case Coarse:
		case Fine:
			results.push_back({ positions[idx], m });
			if (++idx < positions.size()) {
				move(positions[idx]);
				break;
			}
			{
				std::string dbg;
				for (auto &r : results)
					dbg += " " + std::to_string(r.first) + ":" + std::to_string((int)(r.second * 10));
				printf("autofocus %s:%s\n", state == Coarse ? "grossa" : "fine", dbg.c_str());
				auto best = std::max_element(results.begin(), results.end(),
							     [](auto &a, auto &b) { return a.second < b.second; });
				int b = best->first;
				if (state == Coarse) {
					positions.clear();
					for (int q = std::max(0, b - 60); q <= std::min(1023, b + 60); q += 20)
						positions.push_back(q);
					results.clear();
					idx = 0;
					state = Fine;
					move(positions[0]);
				} else {
					move(b);
					printf("autofocus: posizione %d\n", b);
					state = Monitor;
					ref = 0;
					bad = still = 0;
				}
			}
			break;
		case Monitor:
			if (ref == 0) {
				ref = m;
				break;
			}
			if (m < ref * 0.65 || m > ref * 1.5) {
				bad++;
			} else {
				bad = 0;
				ref = ref * 0.9 + m * 0.1;
			}
			still = (last > 0 && std::fabs(m - last) < last * 0.08) ? still + 1 : 0;
			if (bad >= 15 && still >= 6)
				startScan();
			break;
		}
		last = m;
	}

private:
	enum State { Wait, Coarse, Fine, Monitor };
	int fd = -1;
	State state = Wait;
	unsigned frame = 0, idx = 0;
	int settle = 0, bad = 0, still = 0, stable = 0;
	double ref = 0, last = 0, lastLum = 0;
	std::vector<int> positions;
	std::vector<std::pair<int, double>> results;

	void move(int pos)
	{
		setCtrl(fd, V4L2_CID_FOCUS_ABSOLUTE, pos);
		settle = 2;	/* l'obiettivo si assesta e il fotogramma seguente è esposto a metà movimento */
	}
	void startScan()
	{
		positions.clear();
		for (int q = 0; q <= 900; q += 75)
			positions.push_back(q);
		results.clear();
		idx = 0;
		state = Coarse;
		move(positions[0]);
	}
	/* verde medio del blocco 2x2 in (x, y) */
	static inline int g2(const uint8_t *p, unsigned stride, unsigned x, unsigned y)
	{
		const uint8_t *a = p + (size_t)y * stride + x * 4 + 1, *b = a + stride;
		return a[0] + a[4] + b[0] + b[4];
	}
	/* gradiente al quadrato sopra la soglia del rumore (Tenengrad), centro dell'immagine, diviso luminosità^2 */
	static double sharpness(const uint8_t *p, unsigned w, unsigned h, unsigned stride, double *lumOut = nullptr)
	{
		double edge = 0, lum = 1;
		unsigned n = 1;
		for (unsigned y = h / 4; y + 6 < h * 3 / 4; y += 4)
			for (unsigned x = w / 4; x + 6 < w * 3 / 4; x += 4) {
				int a = g2(p, stride, x, y), dx = g2(p, stride, x + 4, y) - a, dy = g2(p, stride, x, y + 4) - a;
				int d = dx * dx + dy * dy;
				if (d > 400)		/* ~5 livelli per pixel: sotto è rumore */
					edge += d;
				lum += a;
				n++;
			}
		lum /= n;
		if (lumOut)
			*lumOut = lum;
		return edge / n / (lum * lum) * 1000;
	}
};

/* regolazioni dell'ISP software (stesse per le due fotocamere), da GBOS_CAM_CONTRAST / GBOS_CAM_SATURATION */
static void setKnobs(Request *r)
{
	const char *c = getenv("GBOS_CAM_CONTRAST"), *s = getenv("GBOS_CAM_SATURATION");
	r->controls().set(controls::Contrast, c ? (float)atof(c) : 1.4f);
	r->controls().set(controls::Saturation, s ? (float)atof(s) : 1.2f);
}

class UvcCamera
{
public:
	std::string name;		/* "front" / "rear" */
	std::vector<Size2> frames;
	int rot = 0;			/* 0, 90 (orario), 180 o 270 (antiorario): rotazione dell'immagine nel fotogramma */
	int gfd = -1;

	bool open(const std::string &node);
	void handleEvent();
	void drainOutput();
	void checkStall();
	void gadgetStop();
	bool isStreaming() const { return streaming; }
	bool inUse() const { return streaming || cam; }
	static std::vector<UvcCamera *> all;

private:
	/* gadget */
	struct GBuf { void *mem; size_t len; };
	std::vector<GBuf> gbufs;
	std::vector<int> freeBufs;
	std::mutex gmtx;
	std::atomic<bool> streaming{ false };
	unsigned curW = 0, curH = 0;
	std::chrono::steady_clock::time_point lastOut;	/* ultimo fotogramma ritirato dall'host (o avvio) */

	/* libcamera */
	struct CMap { uint8_t *data; void *base; size_t len; };
	std::shared_ptr<Camera> cam;
	std::unique_ptr<FrameBufferAllocator> alloc;
	std::vector<std::unique_ptr<Request>> reqs;
	std::map<const FrameBuffer *, CMap> cmaps;
	unsigned camW = 0, camH = 0, camStride = 0;
	std::atomic<bool> camRunning{ false };
	Autofocus af;

	/* UVC */
	uvc_streaming_control probe = {}, commit = {};
	uint8_t pendingCs = 0;

	void convert(const uint8_t *src, uint8_t *dst);
	void requestComplete(Request *req);
	int cameraStart(unsigned w, unsigned h);
	void cameraStop();
	void gadgetStart(unsigned frameIndex);
	void fillControl(uvc_streaming_control *c, unsigned frameIndex);
	void handleSetup(const usb_ctrlrequest *ctrl, uvc_request_data *resp);
	void handleData(const uvc_request_data *d);
};

/*
 * ABGR8888 (byte R,G,B,A) della fotocamera -> YUYV BT.601 "limited", con ridimensionamento al più vicino e, se
 * richiesto, rotazione di 90°. Con il pannello verticale ruotato da Android (ROTATION_90) l'app Fotocamera gira
 * l'anteprima delle webcam (orientamento del sensore 0): le webcam dichiarano fotogrammi verticali con l'immagine
 * ruotata al contrario, e l'app la rimette dritta e orizzontale. Il verso dipende dalla fotocamera (anteriore e
 * posteriore l'app le ruota in versi opposti).
 */
static inline void yuyv(const uint8_t *p0, const uint8_t *p1, uint8_t *o)
{
	int r = (p0[0] + p1[0]) / 2, g = (p0[1] + p1[1]) / 2, b = (p0[2] + p1[2]) / 2;
	o[0] = (uint8_t)((66 * p0[0] + 129 * p0[1] + 25 * p0[2] + 128) / 256 + 16);
	o[1] = (uint8_t)((-38 * r - 74 * g + 112 * b + 128) / 256 + 128);
	o[2] = (uint8_t)((66 * p1[0] + 129 * p1[1] + 25 * p1[2] + 128) / 256 + 16);
	o[3] = (uint8_t)((112 * r - 94 * g - 18 * b + 128) / 256 + 128);
}

void UvcCamera::convert(const uint8_t *src, uint8_t *dst)
{
	if (rot == 90 || rot == 270) {
		/* uscita curW x curH (verticale), sorgente camW x camH (orizzontale) */
		for (unsigned y = 0; y < curH; y++) {
			uint8_t *o = dst + (size_t)y * curW * 2;
			for (unsigned x = 0; x < curW; x += 2) {
				const uint8_t *p[2];
				for (unsigned k = 0; k < 2; k++) {
					unsigned xx = x + k, u, v;
					if (rot == 270) {	/* antiorario */
						u = (curH - 1 - y) * camW / curH;
						v = xx * camH / curW;
					} else {		/* orario */
						u = y * camW / curH;
						v = (curW - 1 - xx) * camH / curW;
					}
					p[k] = src + (size_t)v * camStride + (size_t)u * 4;
				}
				yuyv(p[0], p[1], o);
				o += 4;
			}
		}
		return;
	}
	if (rot == 180) {
		/* capovolta: la HAL dichiara orientamento 90 per tutte e due, l'app gira l'anteriore in verso opposto */
		for (unsigned y = 0; y < curH; y++) {
			const uint8_t *row = src + (size_t)((curH - 1 - y) * camH / curH) * camStride;
			uint8_t *o = dst + (size_t)y * curW * 2;
			for (unsigned x = 0; x < curW; x += 2) {
				const uint8_t *p0 = row + (size_t)((curW - 1 - x) * camW / curW) * 4;
				const uint8_t *p1 = row + (size_t)((curW - 2 - x) * camW / curW) * 4;
				yuyv(p0, p1, o);
				o += 4;
			}
		}
		return;
	}
	for (unsigned y = 0; y < curH; y++) {
		const uint8_t *row = src + (size_t)(y * camH / curH) * camStride;
		uint8_t *o = dst + (size_t)y * curW * 2;
		for (unsigned x = 0; x < curW; x += 2) {
			const uint8_t *p0 = row + (size_t)(x * camW / curW) * 4;
			const uint8_t *p1 = row + (size_t)((x + 1) * camW / curW) * 4;
			yuyv(p0, p1, o);
			o += 4;
		}
	}
}

void UvcCamera::requestComplete(Request *req)
{
	if (req->status() == Request::RequestCancelled || !camRunning)
		return;
	FrameBuffer *fb = req->buffers().begin()->second;
	af.frameDone(cmaps[fb].data, camW, camH, camStride);
	if (streaming) {
		std::lock_guard<std::mutex> l(gmtx);
		if (!freeBufs.empty()) {
			int i = freeBufs.back();
			freeBufs.pop_back();
			convert(cmaps[fb].data, (uint8_t *)gbufs[i].mem);
			v4l2_buffer b = {};
			b.type = V4L2_BUF_TYPE_VIDEO_OUTPUT;
			b.memory = V4L2_MEMORY_MMAP;
			b.index = i;
			b.bytesused = curW * curH * 2;
			if (ioctl(gfd, VIDIOC_QBUF, &b) < 0) {
				perror("QBUF gadget");
				freeBufs.push_back(i);
			}
		}
	}
	req->reuse(Request::ReuseBuffers);
	if (camRunning)
		cam->queueRequest(req);
}

void UvcCamera::cameraStop()
{
	if (!cam)
		return;
	camRunning = false;
	cam->stop();
	af.close();
	cam->requestCompleted.disconnect(this);
	reqs.clear();
	for (auto &m : cmaps)
		munmap(m.second.base, m.second.len);
	cmaps.clear();
	alloc.reset();
	cam->release();
	cam.reset();
}

int UvcCamera::cameraStart(unsigned w, unsigned h)
{
	bool front = name != "rear";
	if (!cmOpen())
		return -1;
	for (auto &c : cm->cameras()) {
		auto loc = c->properties().get(properties::Location);
		if (loc && *loc == (front ? properties::CameraLocationFront : properties::CameraLocationBack))
			cam = c;
	}
	if (!cam || cam->acquire()) {
		fprintf(stderr, "%s: fotocamera non disponibile\n", name.c_str());
		cam.reset();
		return -1;
	}
	auto cfg = cam->generateConfiguration({ StreamRole::VideoRecording });
	StreamConfiguration &sc = cfg->at(0);
	sc.size = Size(w, h);
	sc.pixelFormat = formats::ABGR8888;
	sc.bufferCount = 4;
	cfg->validate();
	if (sc.pixelFormat != formats::ABGR8888 || cam->configure(cfg.get())) {
		fprintf(stderr, "%s: configurazione non supportata: %s\n", name.c_str(), sc.toString().c_str());
		cam->release();
		cam.reset();
		return -1;
	}
	camW = sc.size.width; camH = sc.size.height; camStride = sc.stride;
	printf("%s: %s (stride %u) -> uscita %ux%u\n", name.c_str(), sc.toString().c_str(), camStride, w, h);
	Stream *st = sc.stream();
	alloc = std::make_unique<FrameBufferAllocator>(cam);
	alloc->allocate(st);
	for (const auto &b : alloc->buffers(st)) {
		const FrameBuffer::Plane &pl = b->planes()[0];
		size_t len = pl.offset + pl.length;
		void *m = mmap(nullptr, len, PROT_READ, MAP_SHARED, pl.fd.get(), 0);
		cmaps[b.get()] = { static_cast<uint8_t *>(m) + pl.offset, m, len };
		auto r = cam->createRequest();
		r->addBuffer(st, b.get());
		reqs.push_back(std::move(r));
	}
	cam->requestCompleted.connect(this, &UvcCamera::requestComplete);
	if (!front) {
		/*
		 * ov13b10: il driver parte con guadagno digitale 2,5x, che libcamera non regola: luci bruciate e rumore
		 * amplificato. 1x: l'esposizione automatica usa tempo (fino a 33 ms) e guadagno analogico.
		 */
		std::string s = findSubdev("ov13b10");
		int sfd = s.empty() ? -1 : ::open(s.c_str(), O_RDWR);
		if (sfd >= 0) {
			setCtrl(sfd, V4L2_CID_DIGITAL_GAIN, 1024);
			::close(sfd);
		}
		if (!getenv("GBOS_CAM_NO_AF") && !af.open())
			fprintf(stderr, "%s: motore di messa a fuoco assente\n", name.c_str());
	}
	if (cam->start()) {
		cameraStop();
		return -1;
	}
	camRunning = true;
	for (auto &r : reqs) {
		setKnobs(r.get());
		cam->queueRequest(r.get());
	}
	return 0;
}

std::vector<UvcCamera *> UvcCamera::all;

void UvcCamera::gadgetStop()
{
	if (!streaming && !cam)
		return;
	streaming = false;
	cameraStop();
	int type = V4L2_BUF_TYPE_VIDEO_OUTPUT;
	ioctl(gfd, VIDIOC_STREAMOFF, &type);
	std::lock_guard<std::mutex> l(gmtx);
	for (auto &g : gbufs)
		munmap(g.mem, g.len);
	gbufs.clear();
	freeBufs.clear();
	v4l2_requestbuffers rb = {};
	rb.type = V4L2_BUF_TYPE_VIDEO_OUTPUT;
	rb.memory = V4L2_MEMORY_MMAP;
	ioctl(gfd, VIDIOC_REQBUFS, &rb);
	printf("%s: stream fermato\n", name.c_str());
	for (UvcCamera *o : all)
		if (o->inUse())
			return;
	if (cm) {   // nessuna fotocamera in uso: libcamera chiusa, CAMSS si spegne
		cm->stop();
		cm.reset();
		printf("libcamera chiusa, fotocamere spente\n");
	}
}

void UvcCamera::gadgetStart(unsigned frameIndex)
{
	if (frameIndex < 1 || frameIndex > frames.size())
		frameIndex = 1;
	/* uvcvideo ripete il COMMIT all'avvio dello stream: se il formato non cambia non si riparte */
	if (streaming && frames[frameIndex - 1].w == curW && frames[frameIndex - 1].h == curH)
		return;
	gadgetStop();
	/* una fotocamera alla volta (CSID e VFE condivisi): se l'host ne apre un'altra, la precedente l'ha già chiusa
	 * (in bulk non lo sappiamo subito, vedi checkStall) */
	for (UvcCamera *o : all)
		if (o != this && o->isStreaming()) {
			printf("%s: fermo %s\n", name.c_str(), o->name.c_str());
			o->gadgetStop();
		}
	curW = frames[frameIndex - 1].w;
	curH = frames[frameIndex - 1].h;
	v4l2_format f = {};
	f.type = V4L2_BUF_TYPE_VIDEO_OUTPUT;
	f.fmt.pix.width = curW;
	f.fmt.pix.height = curH;
	f.fmt.pix.pixelformat = V4L2_PIX_FMT_YUYV;
	f.fmt.pix.field = V4L2_FIELD_NONE;
	f.fmt.pix.sizeimage = curW * curH * 2;
	if (ioctl(gfd, VIDIOC_S_FMT, &f) < 0)
		perror("S_FMT gadget");
	v4l2_requestbuffers rb = {};
	rb.count = 4;
	rb.type = V4L2_BUF_TYPE_VIDEO_OUTPUT;
	rb.memory = V4L2_MEMORY_MMAP;
	if (ioctl(gfd, VIDIOC_REQBUFS, &rb) < 0) {
		perror("REQBUFS gadget");
		return;
	}
	{
		std::lock_guard<std::mutex> l(gmtx);
		for (unsigned i = 0; i < rb.count; i++) {
			v4l2_buffer b = {};
			b.type = rb.type;
			b.memory = V4L2_MEMORY_MMAP;
			b.index = i;
			ioctl(gfd, VIDIOC_QUERYBUF, &b);
			void *m = mmap(nullptr, b.length, PROT_READ | PROT_WRITE, MAP_SHARED, gfd, b.m.offset);
			gbufs.push_back({ m, b.length });
			freeBufs.push_back(i);
		}
	}
	int type = V4L2_BUF_TYPE_VIDEO_OUTPUT;
	if (ioctl(gfd, VIDIOC_STREAMON, &type) < 0)
		perror("STREAMON gadget");
	streaming = true;
	lastOut = std::chrono::steady_clock::now();
	printf("%s: stream %ux%u avviato\n", name.c_str(), curW, curH);
	bool tr = rot == 90 || rot == 270;
	if (cameraStart(tr ? curH : curW, tr ? curW : curH) < 0)
		printf("%s: fotocamera non avviata, il gadget resta senza immagini\n", name.c_str());
}

/* --- protocollo UVC: PROBE/COMMIT --------------------------------------------------------------------- */
void UvcCamera::fillControl(uvc_streaming_control *c, unsigned frameIndex)
{
	if (frameIndex < 1 || frameIndex > frames.size())
		frameIndex = 1;
	const Size2 &s = frames[frameIndex - 1];
	memset(c, 0, sizeof(*c));
	c->bmHint = 1;
	c->bFormatIndex = 1;
	c->bFrameIndex = frameIndex;
	c->dwFrameInterval = 333333;
	c->dwMaxVideoFrameSize = s.w * s.h * 2;
	c->dwMaxPayloadTransferSize = kPayload;
	c->bmFramingInfo = 3;
	c->bPreferedVersion = 1;
	c->bMaxVersion = 1;
}

void UvcCamera::handleSetup(const usb_ctrlrequest *ctrl, uvc_request_data *resp)
{
	resp->length = -EL2HLT;		/* STALL per tutto ciò che non gestiamo (controlli di immagine, ecc.) */
	if ((ctrl->bRequestType & USB_TYPE_MASK) != USB_TYPE_CLASS)
		return;
	uint8_t cs = le16toh(ctrl->wValue) >> 8;
	uint8_t intf = le16toh(ctrl->wIndex) & 0xff;
	if (intf != 1 || (cs != UVC_VS_PROBE_CONTROL && cs != UVC_VS_COMMIT_CONTROL))
		return;		/* interfaccia 0 = controllo: nessun controllo esposto */
	uvc_streaming_control *c = (uvc_streaming_control *)resp->data;
	resp->length = sizeof(*c);
	switch (ctrl->bRequest) {
	case UVC_SET_CUR:
		pendingCs = cs;
		break;
	case UVC_GET_CUR:
		memcpy(c, cs == UVC_VS_PROBE_CONTROL ? &probe : &commit, sizeof(*c));
		break;
	case UVC_GET_MIN: case UVC_GET_DEF:
		fillControl(c, 1);
		break;
	case UVC_GET_MAX:
		fillControl(c, frames.size());
		break;
	case UVC_GET_RES:
		memset(c, 0, sizeof(*c));
		break;
	case UVC_GET_LEN:
		resp->data[0] = sizeof(*c); resp->data[1] = 0; resp->length = 2;
		break;
	case UVC_GET_INFO:
		resp->data[0] = 3; resp->length = 1;
		break;
	}
	resp->length = std::min<int>(resp->length, le16toh(ctrl->wLength));
}

void UvcCamera::handleData(const uvc_request_data *d)
{
	const uvc_streaming_control *in = (const uvc_streaming_control *)d->data;
	uvc_streaming_control *target = pendingCs == UVC_VS_COMMIT_CONTROL ? &commit : &probe;
	fillControl(target, in->bFrameIndex);	/* il formato è uno solo: si accetta l'indice di frame chiesto */
	if (pendingCs == UVC_VS_COMMIT_CONTROL) {
		printf("%s: COMMIT frame %u (%ux%u)\n", name.c_str(), target->bFrameIndex,
		       frames[target->bFrameIndex - 1].w, frames[target->bFrameIndex - 1].h);
		gadgetStart(target->bFrameIndex);
	}
}

bool UvcCamera::open(const std::string &node)
{
	gfd = ::open(node.c_str(), O_RDWR | O_NONBLOCK);
	if (gfd < 0) {
		perror(node.c_str());
		return false;
	}
	fillControl(&probe, 1);
	fillControl(&commit, 1);
	for (unsigned ev : { UVC_EVENT_CONNECT, UVC_EVENT_DISCONNECT, UVC_EVENT_SETUP, UVC_EVENT_DATA,
			     UVC_EVENT_STREAMON, UVC_EVENT_STREAMOFF }) {
		v4l2_event_subscription sub = {};
		sub.type = ev;
		ioctl(gfd, VIDIOC_SUBSCRIBE_EVENT, &sub);	/* SETUP collega il gadget al bus */
	}
	printf("%s: %s, %zu risoluzioni\n", name.c_str(), node.c_str(), frames.size());
	return true;
}

void UvcCamera::handleEvent()
{
	v4l2_event ev = {};
	if (ioctl(gfd, VIDIOC_DQEVENT, &ev))
		return;
	uvc_event *ue = (uvc_event *)&ev.u.data;
	uvc_request_data resp = {};
	switch (ev.type) {
	case UVC_EVENT_CONNECT: printf("%s: host collegato\n", name.c_str()); break;
	case UVC_EVENT_DISCONNECT: printf("%s: host scollegato\n", name.c_str()); gadgetStop(); break;
	case UVC_EVENT_SETUP:
		handleSetup(&ue->req, &resp);
		ioctl(gfd, UVCIOC_SEND_RESPONSE, &resp);
		break;
	case UVC_EVENT_DATA: handleData(&ue->data); break;
	case UVC_EVENT_STREAMOFF: gadgetStop(); break;
	default: break;
	}
}

void UvcCamera::drainOutput()	/* buffer inviati all'host: tornano liberi */
{
	v4l2_buffer b = {};
	b.type = V4L2_BUF_TYPE_VIDEO_OUTPUT;
	b.memory = V4L2_MEMORY_MMAP;
	std::lock_guard<std::mutex> l(gmtx);
	while (ioctl(gfd, VIDIOC_DQBUF, &b) == 0) {
		freeBufs.push_back(b.index);
		lastOut = std::chrono::steady_clock::now();
	}
}

/*
 * Fine dello stream lato host. In bulk uvcvideo lo segnala solo con CLEAR_FEATURE(ENDPOINT_HALT), che dummy_hcd
 * gestisce da sé senza passarlo al gadget: nessun evento STREAMOFF. Se l'host non ritira fotogrammi per 2 s lo
 * stream si considera chiuso e la fotocamera viene rilasciata (serve all'altra: CSID/VFE sono condivisi). Al
 * prossimo avvio l'host rimanda PROBE/COMMIT e si riparte.
 */
void UvcCamera::checkStall()
{
	if (!streaming)
		return;
	std::unique_lock<std::mutex> l(gmtx);
	bool stalled = freeBufs.size() < gbufs.size() &&
		       std::chrono::steady_clock::now() - lastOut > std::chrono::seconds(2);
	if (!stalled && std::chrono::steady_clock::now() - lastOut > std::chrono::seconds(4))
		stalled = true;		/* nemmeno fotogrammi dalla fotocamera */
	l.unlock();
	if (stalled) {
		printf("%s: l'host non legge più, stream chiuso\n", name.c_str());
		gadgetStop();
	}
}

/*
 * Il lato host (uvcvideo) mette in autosospensione la webcam quando nessuno la usa; con dummy_hcd una porta
 * sospesa fa fallire i trasferimenti. Si tengono le webcam sempre attive: power/control = on sui dispositivi USB
 * con il nostro nome ("Pad 5 ..."). Da un thread a parte e solo a enumerazione finita (driver uvcvideo collegato):
 * la scrittura prende il lock del dispositivo, che durante la probe resta occupato in attesa delle nostre risposte.
 */
static void keepAwake()
{
	DIR *d = opendir("/sys/bus/usb/devices");
	if (!d)
		return;
	while (dirent *e = readdir(d)) {
		std::string base = std::string("/sys/bus/usb/devices/") + e->d_name;
		char buf[128] = "";
		FILE *f = fopen((base + "/product").c_str(), "r");
		if (!f)
			continue;
		fgets(buf, sizeof(buf), f);
		fclose(f);
		if (strncmp(buf, "Pad 5 ", 6) || access((base + "/" + e->d_name + ":1.1/driver").c_str(), F_OK))
			continue;
		f = fopen((base + "/power/control").c_str(), "r");
		if (f) {
			fgets(buf, sizeof(buf), f);
			fclose(f);
			if (!strncmp(buf, "on", 2))
				continue;
		}
		f = fopen((base + "/power/control").c_str(), "w");
		if (f) {
			fputs("on", f);
			fclose(f);
			printf("autosospensione disattivata per %s\n", e->d_name);
		}
	}
	closedir(d);
}

int main(int argc, char **argv)
{
	setvbuf(stdout, nullptr, _IOLBF, 0);
	std::vector<std::unique_ptr<UvcCamera>> cams;
	std::vector<std::string> nodes;
	for (int i = 1; i < argc; i++) {
		std::string a = argv[i];
		size_t eq = a.find('=');
		if (eq == std::string::npos)
			continue;
		size_t colon = a.find(':', eq);
		auto c = std::make_unique<UvcCamera>();
		c->name = a.substr(0, eq);
		nodes.push_back(a.substr(eq + 1, colon == std::string::npos ? std::string::npos : colon - eq - 1));
		std::string res = colon == std::string::npos ? "1280x720,1280x960,640x480" : a.substr(colon + 1);
		size_t at = res.find('@');
		if (at != std::string::npos) {
			c->rot = atoi(res.c_str() + at + 1);
			res = res.substr(0, at);
		}
		for (size_t p = 0; p < res.size();) {
			size_t q = res.find(',', p);
			if (q == std::string::npos)
				q = res.size();
			Size2 s;
			if (sscanf(res.substr(p, q - p).c_str(), "%ux%u", &s.w, &s.h) == 2)
				c->frames.push_back(s);
			p = q + 1;
		}
		cams.push_back(std::move(c));
	}
	if (cams.empty()) {
		fprintf(stderr, "uso: gbos-uvcd <front|rear>=<nodo gadget>[:<LxA>,...] ...\n");
		return 2;
	}
	std::vector<pollfd> pfds;
	std::vector<UvcCamera *> owners;
	for (size_t i = 0; i < cams.size(); i++) {
		if (!cams[i]->open(nodes[i]))
			continue;
		pfds.push_back({ cams[i]->gfd, POLLPRI | POLLOUT, 0 });
		owners.push_back(cams[i].get());
		UvcCamera::all.push_back(cams[i].get());
	}
	if (pfds.empty())
		return 1;
	std::thread([] {
		for (;;) {	/* anche dopo una nuova enumerazione */
			keepAwake();
			sleep(3);
		}
	}).detach();
	for (;;) {
		/* POLLOUT solo durante lo stream: senza buffer in coda vb2 segnala sempre errore (ciclo a vuoto) */
		for (size_t i = 0; i < pfds.size(); i++) {
			pfds[i].events = POLLPRI | (owners[i]->isStreaming() ? POLLOUT : 0);
			pfds[i].revents = 0;
		}
		int n = poll(pfds.data(), pfds.size(), 500);
		for (auto *o : owners)
			o->checkStall();
		if (n <= 0)
			continue;
		for (size_t i = 0; i < pfds.size(); i++) {
			if (pfds[i].revents & POLLPRI)
				owners[i]->handleEvent();
			if (owners[i]->isStreaming() && (pfds[i].revents & POLLOUT))
				owners[i]->drainOutput();
		}
	}
}
