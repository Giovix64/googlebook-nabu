// Prova del display via KMS "nudo" (senza libdrm): trova il primo connettore collegato,
// crea un dumb buffer, disegna barre colorate e lo mostra con SETCRTC.
// Uso sul tablet: /tmp/drmtest [secondi]
#include <fcntl.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/mman.h>
#include <unistd.h>
#include <drm/drm.h>
#include <drm/drm_mode.h>

static int xioctl(int fd, unsigned long req, void *arg) {
    int r;
    do { r = ioctl(fd, req, arg); } while (r == -1);
    return r;
}

int main(int argc, char **argv) {
    int secs = argc > 1 ? atoi(argv[1]) : 30;
    int fd = open("/dev/dri/card0", O_RDWR | O_CLOEXEC);
    if (fd < 0) { perror("open card0"); return 1; }
    ioctl(fd, DRM_IOCTL_SET_MASTER, 0);

    struct drm_mode_card_res res = {0};
    if (ioctl(fd, DRM_IOCTL_MODE_GETRESOURCES, &res)) { perror("GETRESOURCES"); return 1; }
    uint32_t *conns = calloc(res.count_connectors, 4), *crtcs = calloc(res.count_crtcs, 4);
    uint32_t *encs = calloc(res.count_encoders, 4), *fbs = calloc(res.count_fbs + 1, 4);
    res.connector_id_ptr = (uintptr_t)conns; res.crtc_id_ptr = (uintptr_t)crtcs;
    res.encoder_id_ptr = (uintptr_t)encs; res.fb_id_ptr = (uintptr_t)fbs;
    ioctl(fd, DRM_IOCTL_MODE_GETRESOURCES, &res);
    printf("connettori %u, crtc %u, encoder %u\n", res.count_connectors, res.count_crtcs, res.count_encoders);

    for (uint32_t i = 0; i < res.count_connectors; i++) {
        struct drm_mode_get_connector c = { .connector_id = conns[i] };
        ioctl(fd, DRM_IOCTL_MODE_GETCONNECTOR, &c);          // prima chiamata: conteggi
        struct drm_mode_modeinfo *modes = calloc(c.count_modes ? c.count_modes : 1, sizeof(*modes));
        uint32_t *cencs = calloc(c.count_encoders ? c.count_encoders : 1, 4);
        uint32_t *props = calloc(c.count_props ? c.count_props : 1, 4);
        uint64_t *pvals = calloc(c.count_props ? c.count_props : 1, 8);
        c.modes_ptr = (uintptr_t)modes; c.encoders_ptr = (uintptr_t)cencs;
        c.props_ptr = (uintptr_t)props; c.prop_values_ptr = (uintptr_t)pvals;
        ioctl(fd, DRM_IOCTL_MODE_GETCONNECTOR, &c);
        printf("connettore %u: tipo %u stato %u (1=collegato) modalita' %u\n",
               c.connector_id, c.connector_type, c.connection, c.count_modes);
        for (uint32_t m = 0; m < c.count_modes; m++)
            printf("  %s %ux%u@%u\n", modes[m].name, modes[m].hdisplay, modes[m].vdisplay, modes[m].vrefresh);
        if (c.connection != 1 || !c.count_modes) continue;

        struct drm_mode_modeinfo mode = modes[0];
        uint32_t enc_id = c.encoder_id ? c.encoder_id : cencs[0];
        struct drm_mode_get_encoder e = { .encoder_id = enc_id };
        ioctl(fd, DRM_IOCTL_MODE_GETENCODER, &e);
        uint32_t crtc_id = e.crtc_id;
        if (!crtc_id)
            for (uint32_t k = 0; k < res.count_crtcs; k++)
                if (e.possible_crtcs & (1u << k)) { crtc_id = crtcs[k]; break; }

        struct drm_mode_create_dumb cd = { .width = mode.hdisplay, .height = mode.vdisplay, .bpp = 32 };
        if (ioctl(fd, DRM_IOCTL_MODE_CREATE_DUMB, &cd)) { perror("CREATE_DUMB"); return 1; }
        struct drm_mode_fb_cmd fb = { .width = cd.width, .height = cd.height, .pitch = cd.pitch,
                                      .bpp = 32, .depth = 24, .handle = cd.handle };
        if (ioctl(fd, DRM_IOCTL_MODE_ADDFB, &fb)) { perror("ADDFB"); return 1; }
        struct drm_mode_map_dumb md = { .handle = cd.handle };
        ioctl(fd, DRM_IOCTL_MODE_MAP_DUMB, &md);
        uint8_t *px = mmap(0, cd.size, PROT_READ | PROT_WRITE, MAP_SHARED, fd, md.offset);
        if (px == MAP_FAILED) { perror("mmap"); return 1; }

        // barre colorate verticali + fascia bianca in alto
        static const uint32_t col[] = { 0x4285F4, 0xEA4335, 0xFBBC05, 0x34A853, 0xFFFFFF, 0x202124, 0x8AB4F8, 0xF28B82 };
        for (uint32_t y = 0; y < cd.height; y++) {
            uint32_t *row = (uint32_t *)(px + (size_t)y * cd.pitch);
            for (uint32_t x = 0; x < cd.width; x++)
                row[x] = (y < cd.height / 8) ? 0xFFFFFF : col[(x * 8) / cd.width];
        }
        struct drm_mode_crtc sc = { .crtc_id = crtc_id, .fb_id = fb.fb_id, .set_connectors_ptr = (uintptr_t)&c.connector_id,
                                    .count_connectors = 1, .mode = mode, .mode_valid = 1 };
        if (ioctl(fd, DRM_IOCTL_MODE_SETCRTC, &sc)) { perror("SETCRTC"); return 1; }
        printf("immagine di prova su crtc %u, %ux%u, per %d s\n", crtc_id, cd.width, cd.height, secs);
        fflush(stdout);
        sleep(secs);
        return 0;
    }
    printf("nessun connettore collegato con modalita'\n");
    return 2;
}
