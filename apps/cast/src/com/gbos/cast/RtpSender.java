package com.gbos.cast;

import java.net.DatagramPacket;
import java.net.DatagramSocket;
import java.net.InetSocketAddress;

/** MPEG-TS over RTP/UDP (payload type 33): up to 7 TS packets per datagram, 90 kHz timestamps. */
final class RtpSender implements TsMux.Out {
    static final int LOCAL_PORT = 19000;

    private final DatagramSocket sock;
    private final InetSocketAddress dst;
    private final byte[] buf = new byte[12 + 7 * 188];
    private final DatagramPacket dp;
    private final int ssrc = (int) (Math.random() * Integer.MAX_VALUE);
    private int n, seq = (int) (Math.random() * 65535);
    volatile long sentBytes;

    RtpSender(InetSocketAddress dst) throws java.io.IOException {
        this.dst = dst;
        DatagramSocket s;
        try { s = new DatagramSocket(LOCAL_PORT); } catch (java.net.SocketException e) { s = new DatagramSocket(); }
        sock = s;
        sock.setSendBufferSize(1 << 20);
        dp = new DatagramPacket(buf, buf.length, dst);
    }

    int localPort() { return sock.getLocalPort(); }

    @Override public void packet(byte[] p) {
        System.arraycopy(p, 0, buf, 12 + n * 188, 188);
        if (++n == 7) flush();
    }

    @Override public void flush() {
        if (n == 0) return;
        long ts = System.nanoTime() / 100000L * 9L;   // 90 kHz
        buf[0] = (byte) 0x80;
        buf[1] = 33;
        buf[2] = (byte) (seq >> 8); buf[3] = (byte) seq;
        seq = (seq + 1) & 0xFFFF;
        buf[4] = (byte) (ts >> 24); buf[5] = (byte) (ts >> 16); buf[6] = (byte) (ts >> 8); buf[7] = (byte) ts;
        buf[8] = (byte) (ssrc >> 24); buf[9] = (byte) (ssrc >> 16); buf[10] = (byte) (ssrc >> 8); buf[11] = (byte) ssrc;
        dp.setData(buf, 0, 12 + n * 188);
        dp.setSocketAddress(dst);
        try {
            sock.send(dp);
            sentBytes += 12 + n * 188;
        } catch (java.io.IOException ignored) {
            // a lost datagram is like a lost packet on air: the sink conceals it
        }
        n = 0;
    }

    void close() { sock.close(); }
}
