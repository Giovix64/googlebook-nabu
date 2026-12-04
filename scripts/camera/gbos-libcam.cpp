// gbos-libcam: prova di libcamera sul Pad 5 (pipeline "simple" + ISP software). Elenca le fotocamere, ne apre una,
// cattura N fotogrammi già elaborati (esposizione/bilanciamento automatici dell'IPA simple) e salva l'ultimo.
//
//   gbos-libcam list
//   gbos-libcam <indice> <larghezza> <altezza> <fotogrammi> <uscita.raw>
//
// Il file è il buffer così com'è (formato e stride stampati); raw2rgb lato PC lo converte.
// Compilazione: vedi scripts/camera/build_libcamera.sh
#include <libcamera/libcamera.h>

#include <chrono>
#include <condition_variable>
#include <cstdio>
#include <cstring>
#include <map>
#include <memory>
#include <mutex>
#include <sys/mman.h>

using namespace libcamera;

static std::mutex mtx;
static std::condition_variable cv;
static int done = 0, wanted = 20;
static std::shared_ptr<Camera> cam;
static Stream *stream;
static const char *outPath;
static std::map<const FrameBuffer *, std::pair<void *, size_t>> maps;

/* prove di regolazione: GBOS_CONTRAST / GBOS_SATURATION / GBOS_GAMMA (controlli dell'IPA simple) */
static void setKnobs(Request *req)
{
	if (const char *v = getenv("GBOS_CONTRAST"))
		req->controls().set(controls::Contrast, (float)atof(v));
	if (const char *v = getenv("GBOS_SATURATION"))
		req->controls().set(controls::Saturation, (float)atof(v));
	if (const char *v = getenv("GBOS_GAMMA"))
		req->controls().set(controls::Gamma, (float)atof(v));
}

static void requestComplete(Request *req)
{
	if (req->status() == Request::RequestCancelled)
		return;
	FrameBuffer *fb = req->buffers().begin()->second;
	const ControlList &md = req->metadata();
	auto exp = md.get(controls::ExposureTime);
	auto gain = md.get(controls::AnalogueGain);
	std::lock_guard<std::mutex> l(mtx);
	done++;
	printf("fotogramma %d: seq %u, %u byte, esposizione %d us, guadagno %.2f\n", done,
	       fb->metadata().sequence, fb->metadata().planes()[0].bytesused,
	       exp ? *exp : -1, gain ? *gain : -1.0);
	if (done == wanted) {
		auto m = maps[fb];
		FILE *f = fopen(outPath, "wb");
		if (f) {
			fwrite(m.first, 1, fb->metadata().planes()[0].bytesused, f);
			fclose(f);
		}
		cv.notify_all();
		return;
	}
	req->reuse(Request::ReuseBuffers);
	setKnobs(req);
	cam->queueRequest(req);
}

int main(int argc, char **argv)
{
	auto cm = std::make_unique<CameraManager>();
	if (cm->start()) {
		fprintf(stderr, "CameraManager non parte\n");
		return 1;
	}
	auto cams = cm->cameras();
	if (argc < 2 || !strcmp(argv[1], "list")) {
		for (size_t i = 0; i < cams.size(); i++) {
			const auto &p = cams[i]->properties();
			auto loc = p.get(properties::Location);
			auto model = p.get(properties::Model);
			std::string m = model ? std::string(*model) : "?";
			printf("%zu: %s  modello=%s posizione=%d\n", i, cams[i]->id().c_str(), m.c_str(), loc ? *loc : -1);
		}
		return 0;
	}
	if (argc < 6) {
		fprintf(stderr, "uso: gbos-libcam list | <indice> <larghezza> <altezza> <fotogrammi> <uscita.raw>\n");
		return 2;
	}
	/* "rear"/"front": per posizione (l'ordine degli indici di libcamera cambia tra un avvio e l'altro) */
	size_t idx = atoi(argv[1]);
	if (!strcmp(argv[1], "rear") || !strcmp(argv[1], "front")) {
		int want = !strcmp(argv[1], "rear") ? properties::CameraLocationBack : properties::CameraLocationFront;
		idx = cams.size();
		for (size_t i = 0; i < cams.size(); i++) {
			auto loc = cams[i]->properties().get(properties::Location);
			if (loc && *loc == want)
				idx = i;
		}
	}
	wanted = atoi(argv[4]);
	outPath = argv[5];
	if (idx >= cams.size()) {
		fprintf(stderr, "fotocamera %zu inesistente\n", idx);
		return 1;
	}
	cam = cams[idx];
	if (cam->acquire()) {
		fprintf(stderr, "acquire fallito\n");
		return 1;
	}
	auto cfg = cam->generateConfiguration({ StreamRole::Viewfinder });
	StreamConfiguration &sc = cfg->at(0);
	sc.size = Size(atoi(argv[2]), atoi(argv[3]));
	sc.bufferCount = 4;
	CameraConfiguration::Status st = cfg->validate();
	printf("configurazione %s: %s\n", st == CameraConfiguration::Valid ? "valida" : "adattata",
	       sc.toString().c_str());
	printf("formato %s stride %u frameSize %u\n", sc.pixelFormat.toString().c_str(), sc.stride, sc.frameSize);
	if (cam->configure(cfg.get())) {
		fprintf(stderr, "configure fallito\n");
		return 1;
	}
	stream = sc.stream();
	FrameBufferAllocator alloc(cam);
	if (alloc.allocate(stream) < 0) {
		fprintf(stderr, "allocazione buffer fallita\n");
		return 1;
	}
	std::vector<std::unique_ptr<Request>> reqs;
	for (const auto &b : alloc.buffers(stream)) {
		const FrameBuffer::Plane &pl = b->planes()[0];
		size_t len = 0;
		for (const auto &p : b->planes())
			len = std::max<size_t>(len, p.offset + p.length);
		void *m = mmap(nullptr, len, PROT_READ, MAP_SHARED, pl.fd.get(), 0);
		maps[b.get()] = { static_cast<uint8_t *>(m) + pl.offset, len };
		auto r = cam->createRequest();
		r->addBuffer(stream, b.get());
		reqs.push_back(std::move(r));
	}
	cam->requestCompleted.connect(requestComplete);
	if (cam->start()) {
		fprintf(stderr, "start fallito\n");
		return 1;
	}
	for (auto &r : reqs) {
		setKnobs(r.get());
		cam->queueRequest(r.get());
	}
	{
		std::unique_lock<std::mutex> l(mtx);
		cv.wait_for(l, std::chrono::seconds(30), [] { return done >= wanted; });
	}
	cam->stop();
	cam->release();
	cam.reset();
	cm->stop();
	printf("fotogrammi: %d -> %s\n", done, outPath);
	return done >= wanted ? 0 : 1;
}
