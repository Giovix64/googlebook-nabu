package com.gbos.cast;

/**
 * MPEG-2 transport stream for Wi-Fi Display (Miracast): PAT, PMT, H.264 video on PID 0x1011 (it also carries the PCR)
 * and AAC (ADTS) or LPCM audio on PID 0x1100, the PIDs the WFD specification uses. Every packet goes to {@link Out}
 * (188 bytes); {@link #flush} after each access unit lets the RTP side send a short datagram instead of waiting.
 */
final class TsMux {
    interface Out {
        void packet(byte[] buf);
        void flush();
    }

    static final int PMT_PID = 0x100, VIDEO_PID = 0x1011, AUDIO_PID = 0x1100;
    private static final long TABLES_EVERY_90K = 9000;     // PAT/PMT at least every 100 ms

    private final Out out;
    private final boolean lpcm;
    private final int[] cc = new int[0x2000];
    private final byte[] pkt = new byte[188];
    private long lastTables = Long.MIN_VALUE;

    TsMux(Out out, boolean lpcm) {
        this.out = out;
        this.lpcm = lpcm;
    }

    /** One H.264 access unit (Annex B, starting with an access unit delimiter). */
    synchronized void video(byte[] au, int len, long pts90, boolean key, long pcr90) {
        if (key || pcr90 - lastTables >= TABLES_EVERY_90K) tables(pcr90);
        byte[] pes = pes(0xE0, au, len, pts90, false);
        packetize(VIDEO_PID, pes, pes.length, pcr90, key);
        out.flush();
    }

    /** One audio access unit: an ADTS AAC frame, or 16-bit big-endian stereo PCM for LPCM. */
    synchronized void audio(byte[] data, int len, long pts90, long now90) {
        if (now90 - lastTables >= TABLES_EVERY_90K) tables(now90);
        byte[] pes;
        if (lpcm) {
            // Wi-Fi Display LPCM header (as Android's own WFD source did): sub-stream 0xA0, 6 audio frames of 80
            // samples per PES (= our 480-sample blocks), no emphasis, 16 bit / 48 kHz (2) / stereo (1)
            byte[] withHdr = new byte[len + 4];
            withHdr[0] = (byte) 0xA0;
            withHdr[1] = 6;
            withHdr[2] = 0;
            withHdr[3] = (byte) ((0 << 6) | (2 << 3) | 1);
            System.arraycopy(data, 0, withHdr, 4, len);
            pes = pes(0xBD, withHdr, withHdr.length, pts90, true);
        } else {
            pes = pes(0xC0, data, len, pts90, true);
        }
        packetize(AUDIO_PID, pes, pes.length, -1, false);
        out.flush();
    }

    // ------------------------------------------------------------------ PES

    private static byte[] pes(int streamId, byte[] data, int len, long pts90, boolean bounded) {
        byte[] p = new byte[14 + len];
        p[0] = 0; p[1] = 0; p[2] = 1; p[3] = (byte) streamId;
        int pesLen = bounded ? 8 + len : 0;            // video: 0 = unbounded (frames can be > 64 KB)
        if (pesLen > 0xFFFF) pesLen = 0;
        p[4] = (byte) (pesLen >> 8); p[5] = (byte) pesLen;
        p[6] = (byte) 0x84;                            // '10', not scrambled, data aligned
        p[7] = (byte) 0x80;                            // PTS only
        p[8] = 5;
        writeTs(p, 9, 0x2, pts90);
        System.arraycopy(data, 0, p, 14, len);
        return p;
    }

    private static void writeTs(byte[] b, int o, int prefix, long t) {
        t &= 0x1FFFFFFFFL;
        b[o] = (byte) ((prefix << 4) | (int) ((t >> 29) & 0x0E) | 1);
        b[o + 1] = (byte) (t >> 22);
        b[o + 2] = (byte) (((t >> 14) & 0xFE) | 1);
        b[o + 3] = (byte) (t >> 7);
        b[o + 4] = (byte) (((t << 1) & 0xFE) | 1);
    }

    // ------------------------------------------------------------------ TS packets

    private void packetize(int pid, byte[] d, int len, long pcr90, boolean randomAccess) {
        int pos = 0;
        boolean first = true;
        while (pos < len) {
            boolean withPcr = first && pcr90 >= 0;
            boolean rai = first && randomAccess;
            int minAf = withPcr ? 8 : rai ? 2 : 0;    // length byte + flags (+ 6 bytes PCR)
            int payload = Math.min(len - pos, 184 - minAf);
            int af = 184 - payload;                    // adaptation field size including its length byte
            pkt[0] = 0x47;
            pkt[1] = (byte) ((first ? 0x40 : 0) | ((pid >> 8) & 0x1F));
            pkt[2] = (byte) pid;
            pkt[3] = (byte) ((af > 0 ? 0x30 : 0x10) | (cc[pid] & 0x0F));
            cc[pid] = (cc[pid] + 1) & 0x0F;
            int i = 4;
            if (af > 0) {
                pkt[i++] = (byte) (af - 1);
                if (af > 1) {
                    pkt[i++] = (byte) ((withPcr ? 0x10 : 0) | (rai ? 0x40 : 0));
                    if (withPcr) {
                        long base = pcr90 & 0x1FFFFFFFFL;
                        pkt[i++] = (byte) (base >> 25);
                        pkt[i++] = (byte) (base >> 17);
                        pkt[i++] = (byte) (base >> 9);
                        pkt[i++] = (byte) (base >> 1);
                        pkt[i++] = (byte) (((base & 1) << 7) | 0x7E);
                        pkt[i++] = 0;
                    }
                    while (i < 4 + af) pkt[i++] = (byte) 0xFF;
                }
            }
            System.arraycopy(d, pos, pkt, i, payload);
            pos += payload;
            first = false;
            out.packet(pkt);
        }
    }

    private void tables(long now90) {
        lastTables = now90;
        // PAT: program 1 -> PMT
        byte[] pat = {0x00, (byte) 0xB0, 0, 0x00, 0x01, (byte) 0xC1, 0x00, 0x00,
                0x00, 0x01, (byte) (0xE0 | (PMT_PID >> 8)), (byte) PMT_PID, 0, 0, 0, 0};
        section(0, pat);
        // PMT: PCR on the video PID, H.264 (0x1B) + AAC ADTS (0x0F) or LPCM (0x83)
        byte[] pmt = {0x02, (byte) 0xB0, 0, 0x00, 0x01, (byte) 0xC1, 0x00, 0x00,
                (byte) (0xE0 | (VIDEO_PID >> 8)), (byte) VIDEO_PID, (byte) 0xF0, 0x00,
                0x1B, (byte) (0xE0 | (VIDEO_PID >> 8)), (byte) VIDEO_PID, (byte) 0xF0, 0x00,
                (byte) (lpcm ? 0x83 : 0x0F), (byte) (0xE0 | (AUDIO_PID >> 8)), (byte) AUDIO_PID, (byte) 0xF0, 0x00,
                0, 0, 0, 0};
        if (lpcm) {
            // LPCM audio descriptor (tag 0x83): 48 kHz (2), 16 bit, stereo -> 83 02 46 3f; ES_info_length = 4
            byte[] d = new byte[pmt.length + 4];
            System.arraycopy(pmt, 0, d, 0, pmt.length - 4);
            d[21] = 0x04;
            d[22] = (byte) 0x83; d[23] = 0x02; d[24] = (byte) 0x46; d[25] = (byte) 0x3F;
            pmt = d;
        }
        section(PMT_PID, pmt);
    }

    /** Writes a PSI section (last 4 bytes = room for the CRC) in one packet. */
    private void section(int pid, byte[] s) {
        int sectionLength = s.length - 3;
        s[1] = (byte) (0xB0 | ((sectionLength >> 8) & 0x0F));
        s[2] = (byte) sectionLength;
        int crc = crc32(s, s.length - 4);
        s[s.length - 4] = (byte) (crc >> 24); s[s.length - 3] = (byte) (crc >> 16);
        s[s.length - 2] = (byte) (crc >> 8); s[s.length - 1] = (byte) crc;
        pkt[0] = 0x47;
        pkt[1] = (byte) (0x40 | ((pid >> 8) & 0x1F));
        pkt[2] = (byte) pid;
        pkt[3] = (byte) (0x10 | (cc[pid] & 0x0F));
        cc[pid] = (cc[pid] + 1) & 0x0F;
        pkt[4] = 0;                                   // pointer field
        System.arraycopy(s, 0, pkt, 5, s.length);
        for (int i = 5 + s.length; i < 188; i++) pkt[i] = (byte) 0xFF;
        out.packet(pkt);
    }

    private static int crc32(byte[] b, int len) {
        int crc = 0xFFFFFFFF;
        for (int i = 0; i < len; i++) {
            crc ^= (b[i] & 0xFF) << 24;
            for (int k = 0; k < 8; k++) crc = (crc & 0x80000000) != 0 ? (crc << 1) ^ 0x04C11DB7 : crc << 1;
        }
        return crc;
    }
}
