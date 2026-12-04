// gbos-regdom: imposta il paese del Wi-Fi nel kernel (come "iw reg set XX"), senza libnl.
// All'avvio cfg80211 non trova regulatory.db (/vendor non è ancora montato) e resta sul dominio mondiale
// "00": niente 5 GHz sui canali DFS. Una richiesta di paese fa ricaricare il database e applica le regole.
//
//   gbos-regdom IT
// Compilazione: aarch64-linux-gnu-gcc -static -O2 -o gbos-regdom gbos-regdom.c
#include <linux/genetlink.h>
#include <linux/netlink.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <unistd.h>
#include <net/if.h>

#define NL80211_CMD_GET_REG 31
#define NL80211_CMD_REQ_SET_REG 27
#define NL80211_CMD_RELOAD_REGDB 126
#define NL80211_ATTR_REG_ALPHA2 33
#define NL80211_CMD_GET_WIPHY 1
#define NL80211_ATTR_WIPHY_BANDS 22
#define NL80211_ATTR_SPLIT_WIPHY_DUMP 174
#define BAND_FREQS 1
#define FREQ_FREQ 1
#define FREQ_DISABLED 2
#define FREQ_NO_IR 3
#define FREQ_RADAR 5

struct msg { struct nlmsghdr n; struct genlmsghdr g; char buf[256]; };

static void put_attr(struct msg *m, int type, const void *data, int len) {
    struct nlattr *a = (struct nlattr *)((char *)m + NLMSG_ALIGN(m->n.nlmsg_len));
    a->nla_type = type; a->nla_len = NLA_HDRLEN + len;
    memcpy((char *)a + NLA_HDRLEN, data, len);
    m->n.nlmsg_len = NLMSG_ALIGN(m->n.nlmsg_len) + NLA_ALIGN(a->nla_len);
}

static int talk(int fd, struct msg *m, char *reply, int size) {
    struct sockaddr_nl k = {.nl_family = AF_NETLINK};
    if (sendto(fd, m, m->n.nlmsg_len, 0, (struct sockaddr *)&k, sizeof k) < 0) return -1;
    return recv(fd, reply, size, 0);
}

#define NLA_NEXT(a) ((struct nlattr *)((char *)(a) + NLA_ALIGN((a)->nla_len)))
#define NLA_OK(a, rem) ((rem) >= (int)sizeof(struct nlattr) && (a)->nla_len >= sizeof(struct nlattr) && (a)->nla_len <= (rem))
#define NLA_DATA(a) ((char *)(a) + NLA_HDRLEN)

// elenco dei canali come li vede il driver: attivo / solo ascolto (no-IR) / radar (DFS) / disattivato
static int list_channels(int fd, int family) {
    struct msg m = {0}; static char r[1 << 16]; int seen = 0;
    m.n.nlmsg_len = NLMSG_LENGTH(GENL_HDRLEN); m.n.nlmsg_type = family;
    m.n.nlmsg_flags = NLM_F_REQUEST | NLM_F_DUMP; m.n.nlmsg_seq = 9; m.g.cmd = NL80211_CMD_GET_WIPHY;
    put_attr(&m, NL80211_ATTR_SPLIT_WIPHY_DUMP, "", 0);
    struct sockaddr_nl k = {.nl_family = AF_NETLINK};
    if (sendto(fd, &m, m.n.nlmsg_len, 0, (struct sockaddr *)&k, sizeof k) < 0) return 1;
    for (;;) {
        int n = recv(fd, r, sizeof r, 0);
        if (n <= 0) return 1;
        for (struct nlmsghdr *h = (struct nlmsghdr *)r; NLMSG_OK(h, n); h = NLMSG_NEXT(h, n)) {
            if (h->nlmsg_type == NLMSG_DONE) return seen ? 0 : 1;
            if (h->nlmsg_type == NLMSG_ERROR) return 1;
            int rem = h->nlmsg_len - NLMSG_LENGTH(GENL_HDRLEN);
            for (struct nlattr *a = (struct nlattr *)((char *)NLMSG_DATA(h) + GENL_HDRLEN); NLA_OK(a, rem); rem -= NLA_ALIGN(a->nla_len), a = NLA_NEXT(a)) {
                if ((a->nla_type & 0x3fff) != NL80211_ATTR_WIPHY_BANDS) continue;
                int r1 = a->nla_len - NLA_HDRLEN;
                for (struct nlattr *band = (struct nlattr *)NLA_DATA(a); NLA_OK(band, r1); r1 -= NLA_ALIGN(band->nla_len), band = NLA_NEXT(band)) {
                    int r2 = band->nla_len - NLA_HDRLEN;
                    for (struct nlattr *ba = (struct nlattr *)NLA_DATA(band); NLA_OK(ba, r2); r2 -= NLA_ALIGN(ba->nla_len), ba = NLA_NEXT(ba)) {
                        if ((ba->nla_type & 0x3fff) != BAND_FREQS) continue;
                        int r3 = ba->nla_len - NLA_HDRLEN;
                        for (struct nlattr *fq = (struct nlattr *)NLA_DATA(ba); NLA_OK(fq, r3); r3 -= NLA_ALIGN(fq->nla_len), fq = NLA_NEXT(fq)) {
                            unsigned mhz = 0; int dis = 0, noir = 0, radar = 0;
                            int r4 = fq->nla_len - NLA_HDRLEN;
                            for (struct nlattr *x = (struct nlattr *)NLA_DATA(fq); NLA_OK(x, r4); r4 -= NLA_ALIGN(x->nla_len), x = NLA_NEXT(x)) {
                                int t = x->nla_type & 0x3fff;
                                if (t == FREQ_FREQ) mhz = *(unsigned *)NLA_DATA(x);
                                else if (t == FREQ_DISABLED) dis = 1;
                                else if (t == FREQ_NO_IR) noir = 1;
                                else if (t == FREQ_RADAR) radar = 1;
                            }
                            if (!mhz) continue;
                            seen = 1;
                            printf("%u MHz%s%s%s\n", mhz, dis ? " DISATTIVATO" : "", noir ? " solo-ascolto" : "", radar ? " radar(DFS)" : "");
                        }
                    }
                }
            }
        }
    }
}

// risparmio energetico del Wi-Fi: "ps" stampa lo stato, "ps on|off" lo imposta (NL80211_CMD_*_POWER_SAVE)
static int power_save(int fd, int family, int set, int on) {
    struct msg m = {0}; char r[4096];
    unsigned ifi = if_nametoindex("wlan0");
    if (!ifi) { fprintf(stderr, "wlan0 non trovata\n"); return 1; }
    m.n.nlmsg_len = NLMSG_LENGTH(GENL_HDRLEN); m.n.nlmsg_type = family;
    m.n.nlmsg_flags = NLM_F_REQUEST | (set ? NLM_F_ACK : 0); m.n.nlmsg_seq = 11; m.g.cmd = set ? 61 : 62;   /* NL80211_CMD_SET/GET_POWER_SAVE */
    put_attr(&m, 3 /* NL80211_ATTR_IFINDEX */, &ifi, 4);
    if (set) { unsigned v = on; put_attr(&m, 93 /* NL80211_ATTR_PS_STATE */, &v, 4); }
    int n = talk(fd, &m, r, sizeof r);
    struct nlmsghdr *h = (struct nlmsghdr *)r;
    if (n <= 0) return 1;
    if (h->nlmsg_type == NLMSG_ERROR) {
        int e = ((struct nlmsgerr *)NLMSG_DATA(h))->error;
        if (e) { fprintf(stderr, "errore %d\n", e); return 1; }
        printf("risparmio energetico Wi-Fi: %s\n", on ? "acceso" : "spento");
        return 0;
    }
    int len = h->nlmsg_len - NLMSG_LENGTH(GENL_HDRLEN);
    struct nlattr *a = (struct nlattr *)((char *)NLMSG_DATA(h) + GENL_HDRLEN);
    while (len >= (int)sizeof *a && a->nla_len >= sizeof *a) {
        if (a->nla_type == 93) printf("risparmio energetico Wi-Fi: %s\n", *(unsigned *)((char *)a + NLA_HDRLEN) ? "acceso" : "spento");
        len -= NLA_ALIGN(a->nla_len); a = (struct nlattr *)((char *)a + NLA_ALIGN(a->nla_len));
    }
    return 0;
}

int main(int argc, char **argv) {
    int get = argc == 1;   // senza argomenti: stampa il paese attuale
    int chans = argc == 2 && !strcmp(argv[1], "channels");   // elenco dei canali secondo il driver
    int ps = argc >= 2 && !strcmp(argv[1], "ps");
    int phy = -1;                                             // "phy N": regole assegnate alla scheda N
    if (argc == 3 && !strcmp(argv[1], "phy")) { phy = atoi(argv[2]); get = 1; }
    if (!get && !chans && !ps && phy < 0 && (argc != 2 || strlen(argv[1]) != 2)) { fprintf(stderr, "uso: gbos-regdom [XX]\n"); return 2; }
    int fd = socket(AF_NETLINK, SOCK_RAW, NETLINK_GENERIC);
    if (fd < 0) { perror("socket"); return 1; }

    // 1. id della famiglia "nl80211"
    struct msg m = {0}; char r[4096];
    m.n.nlmsg_len = NLMSG_LENGTH(GENL_HDRLEN); m.n.nlmsg_type = GENL_ID_CTRL;
    m.n.nlmsg_flags = NLM_F_REQUEST; m.n.nlmsg_seq = 1; m.g.cmd = CTRL_CMD_GETFAMILY; m.g.version = 1;
    put_attr(&m, CTRL_ATTR_FAMILY_NAME, "nl80211", 8);
    int n = talk(fd, &m, r, sizeof r);
    struct nlmsghdr *h = (struct nlmsghdr *)r;
    if (n <= 0 || h->nlmsg_type == NLMSG_ERROR) { fprintf(stderr, "nl80211 non trovato\n"); return 1; }
    int family = -1, len = h->nlmsg_len - NLMSG_LENGTH(GENL_HDRLEN);
    struct nlattr *a = (struct nlattr *)((char *)NLMSG_DATA(h) + GENL_HDRLEN);
    while (len >= (int)sizeof *a && a->nla_len >= sizeof *a) {
        if (a->nla_type == CTRL_ATTR_FAMILY_ID) family = *(unsigned short *)((char *)a + NLA_HDRLEN);
        len -= NLA_ALIGN(a->nla_len); a = (struct nlattr *)((char *)a + NLA_ALIGN(a->nla_len));
    }
    if (family < 0) { fprintf(stderr, "id nl80211 mancante\n"); return 1; }

    if (chans) return list_channels(fd, family);
    if (ps) return power_save(fd, family, argc == 3, argc == 3 && !strcmp(argv[2], "on"));
    if (get) {
        memset(&m, 0, sizeof m);
        m.n.nlmsg_len = NLMSG_LENGTH(GENL_HDRLEN); m.n.nlmsg_type = family;
        m.n.nlmsg_flags = NLM_F_REQUEST; m.n.nlmsg_seq = 3; m.g.cmd = NL80211_CMD_GET_REG;
        if (phy >= 0) { unsigned w = phy; put_attr(&m, 1 /* NL80211_ATTR_WIPHY */, &w, 4); }
        n = talk(fd, &m, r, sizeof r); h = (struct nlmsghdr *)r;
        if (n <= 0 || h->nlmsg_type == NLMSG_ERROR) { fprintf(stderr, "GET_REG fallito\n"); return 1; }
        len = h->nlmsg_len - NLMSG_LENGTH(GENL_HDRLEN);
        a = (struct nlattr *)((char *)NLMSG_DATA(h) + GENL_HDRLEN);
        while (len >= (int)sizeof *a && a->nla_len >= sizeof *a) {
            if (a->nla_type == NL80211_ATTR_REG_ALPHA2) printf("paese Wi-Fi attuale%s: %s\n", phy >= 0 ? " (scheda)" : "", (char *)a + NLA_HDRLEN);
            if (a->nla_type == 196 /* NL80211_ATTR_WIPHY_SELF_MANAGED_REG */) printf("regole gestite dal driver\n");
            len -= NLA_ALIGN(a->nla_len); a = (struct nlattr *)((char *)a + NLA_ALIGN(a->nla_len));
        }
        return 0;
    }

    // 2. ricarica regulatory.db (all'avvio /vendor/firmware non era ancora disponibile), poi il paese
    memset(&m, 0, sizeof m);
    m.n.nlmsg_len = NLMSG_LENGTH(GENL_HDRLEN); m.n.nlmsg_type = family;
    m.n.nlmsg_flags = NLM_F_REQUEST | NLM_F_ACK; m.n.nlmsg_seq = 4; m.g.cmd = NL80211_CMD_RELOAD_REGDB;
    n = talk(fd, &m, r, sizeof r); h = (struct nlmsghdr *)r;
    if (n > 0 && h->nlmsg_type == NLMSG_ERROR && ((struct nlmsgerr *)NLMSG_DATA(h))->error)
        fprintf(stderr, "ricarica di regulatory.db: errore %d\n", ((struct nlmsgerr *)NLMSG_DATA(h))->error);
    usleep(500000);
    memset(&m, 0, sizeof m);
    m.n.nlmsg_len = NLMSG_LENGTH(GENL_HDRLEN); m.n.nlmsg_type = family;
    m.n.nlmsg_flags = NLM_F_REQUEST | NLM_F_ACK; m.n.nlmsg_seq = 2; m.g.cmd = NL80211_CMD_REQ_SET_REG;
    char cc[3] = {argv[1][0], argv[1][1], 0};
    put_attr(&m, NL80211_ATTR_REG_ALPHA2, cc, 3);
    n = talk(fd, &m, r, sizeof r);
    h = (struct nlmsghdr *)r;
    if (n > 0 && h->nlmsg_type == NLMSG_ERROR) {
        int err = ((struct nlmsgerr *)NLMSG_DATA(h))->error;
        if (err) { fprintf(stderr, "errore %d\n", err); return 1; }
    }
    printf("paese Wi-Fi: %s\n", cc);
    close(fd);
    return 0;
}
