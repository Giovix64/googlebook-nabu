package com.gbos.cast;

import java.io.BufferedInputStream;
import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStream;
import java.net.InetSocketAddress;
import java.net.ServerSocket;
import java.net.Socket;
import java.net.SocketTimeoutException;
import java.nio.charset.StandardCharsets;
import java.util.HashMap;
import java.util.Locale;
import java.util.Map;

/**
 * Wi-Fi Display source, RTSP side (WFD R1). The tablet listens on TCP 7236 (the port in its WFD information element);
 * the display connects and the capability exchange runs: M1/M2 OPTIONS, M3 GET_PARAMETER (what the display can do),
 * M4 SET_PARAMETER (what we send: H.264 CBP + AAC or LPCM), M5 trigger SETUP, then the display's M6 SETUP and M7
 * PLAY start the stream. Keep-alive GET_PARAMETER every 20 s; TEARDOWN or silence ends the session.
 */
final class WfdSession {
    static final int RTSP_PORT = 7236;

    static final class Params {
        int width, height, fps, ceaIndex;
        boolean audio, lpcm;
        String sinkIp, sourceIp;
        int rtpPort;
        InetSocketAddress rtp() { return new InetSocketAddress(sinkIp, rtpPort); }
        String describe() {
            return width + "×" + height + " · " + fps + " fps · " + (!audio ? "no sound" : lpcm ? "LPCM sound" : "AAC sound");
        }
    }

    interface Callbacks {
        void onSinkConnected(String ip);
        void onNegotiated(Params p);
        void onPlay(Params p);
        void onIdrRequest();
        void onEnded(String reason, boolean error);
    }

    private final Callbacks cb;
    private final long acceptDeadline;
    private volatile boolean stopped, ended, playing;
    private volatile ServerSocket server;
    private volatile Socket sock;
    private OutputStream out;
    private int cseq = 1;
    private final Map<Integer, String> pending = new HashMap<>();
    private final Params params = new Params();
    private final String session = String.format(Locale.ROOT, "%08d", (int) (Math.random() * 90000000) + 10000000);
    private Thread keepAlive;

    WfdSession(Callbacks cb, long acceptTimeoutMs) {
        this.cb = cb;
        this.acceptDeadline = System.currentTimeMillis() + acceptTimeoutMs;
    }

    void start() throws IOException {
        ServerSocket ss = new ServerSocket();
        ss.setReuseAddress(true);
        ss.bind(new InetSocketAddress(RTSP_PORT));
        ss.setSoTimeout(1000);
        server = ss;
        Thread t = new Thread(this::run, "wfd-rtsp");
        t.start();
    }

    void stop() {
        stopped = true;
        boolean bye = playing && out != null;
        // network off the main thread (Android throws NetworkOnMainThreadException: it crashed the app, 13/12)
        Thread t = new Thread(() -> {
            if (bye) {
                // tell the display we are leaving (it would otherwise wait for the keep-alive timeout)
                try { request("SET_PARAMETER", "rtsp://localhost/wfd1.0", "wfd_trigger_method: TEARDOWN\r\n", "M5T"); }
                catch (IOException ignored) { }
            }
            closeAll();
        }, "wfd-stop");
        t.start();
    }

    // ------------------------------------------------------------------ connection

    private void run() {
        try {
            Socket s = null;
            while (!stopped && s == null) {
                try { s = server.accept(); }
                catch (SocketTimeoutException e) {
                    if (System.currentTimeMillis() > acceptDeadline) { end("The display did not answer", true); return; }
                }
            }
            if (stopped) return;
            try { server.close(); } catch (IOException ignored) { }
            sock = s;
            s.setTcpNoDelay(true);
            s.setSoTimeout(75000);
            params.sinkIp = s.getInetAddress().getHostAddress();
            params.sourceIp = s.getLocalAddress().getHostAddress();
            log("=", "sink connected from " + params.sinkIp + " to " + params.sourceIp);
            cb.onSinkConnected(params.sinkIp);
            out = s.getOutputStream();
            InputStream in = new BufferedInputStream(s.getInputStream());
            request("OPTIONS", "*", null, "M1", "Require: org.wfa.wfd1.0");
            while (!stopped) {
                Msg m = read(in);
                if (m == null) { end("The display closed the connection", !playing); return; }
                if (m.response) onResponse(m); else onRequest(m);
            }
        } catch (SocketTimeoutException e) {
            end("The display stopped answering", true);
        } catch (IOException e) {
            if (!stopped) end("Connection lost: " + e.getMessage(), true);
        }
    }

    private void onResponse(Msg m) throws IOException {
        String kind = pending.remove(m.cseq);
        if (kind == null && !pending.isEmpty()) {
            // Samsung TVs (SEC-WDH) answer M3 with the CSeq of M1: take the oldest request still waiting
            int oldest = java.util.Collections.min(pending.keySet());
            kind = pending.remove(oldest);
        }
        if (kind == null) return;
        switch (kind) {
            case "M1":
                m1Done = true;
                maybeM3();
                if (!m3Sent) {
                    // the display's M2 OPTIONS normally follows at once; if it never comes, go on after 1 s
                    Thread t = new Thread(() -> {
                        try { Thread.sleep(1000); } catch (InterruptedException e) { return; }
                        synchronized (WfdSession.this) { m2Done = true; }
                        try { maybeM3(); } catch (IOException ignored) { }
                    }, "wfd-m2-wait");
                    t.setDaemon(true);
                    t.start();
                }
                break;
            case "M3":
                if (m.status != 200) { end("The display refused the request (" + m.status + ")", true); return; }
                choose(m.body);
                cb.onNegotiated(params);
                StringBuilder b = new StringBuilder();
                b.append(String.format(Locale.ROOT,
                        "wfd_video_formats: %02x 00 01 01 %08x 00000000 00000000 00 0000 0000 00 none none\r\n",
                        params.ceaIndex << 3, 1 << params.ceaIndex));
                if (params.audio) b.append(params.lpcm ? "wfd_audio_codecs: LPCM 00000002 00\r\n" : "wfd_audio_codecs: AAC 00000001 00\r\n");
                b.append("wfd_presentation_URL: rtsp://").append(params.sourceIp).append("/wfd1.0/streamid=0 none\r\n");
                b.append("wfd_client_rtp_ports: RTP/AVP/UDP;unicast ").append(params.rtpPort).append(" 0 mode=play\r\n");
                request("SET_PARAMETER", "rtsp://localhost/wfd1.0", b.toString(), "M4");
                break;
            case "M4":
                if (m.status != 200) { end("The display can't show this format (" + m.status + ")", true); return; }
                request("SET_PARAMETER", "rtsp://localhost/wfd1.0", "wfd_trigger_method: SETUP\r\n", "M5");
                break;
            default:
                break;
        }
    }

    private void onRequest(Msg m) throws IOException {
        switch (m.method) {
            case "OPTIONS":
                reply(m, 200, "OK", "Public: org.wfa.wfd1.0, SETUP, TEARDOWN, PLAY, PAUSE, GET_PARAMETER, SET_PARAMETER");
                m2Done = true;
                maybeM3();
                break;
            case "SETUP": {
                String tr = m.headers.getOrDefault("transport", "");
                int i = tr.indexOf("client_port=");
                if (i >= 0) {
                    String p = tr.substring(i + 12).split("[-;]")[0].trim();
                    try { params.rtpPort = Integer.parseInt(p); } catch (NumberFormatException ignored) { }
                }
                reply(m, 200, "OK", "Session: " + session + ";timeout=30",
                        "Transport: RTP/AVP/UDP;unicast;client_port=" + params.rtpPort + ";server_port=" + RtpSender.LOCAL_PORT);
                break;
            }
            case "PLAY":
                reply(m, 200, "OK", "Session: " + session, "Range: npt=now-");
                if (!playing) {
                    playing = true;
                    cb.onPlay(params);
                    startKeepAlive();
                }
                break;
            case "PAUSE":
                reply(m, 200, "OK", "Session: " + session);
                break;
            case "TEARDOWN":
                reply(m, 200, "OK", "Session: " + session);
                end("The display ended the session", false);
                break;
            case "SET_PARAMETER":
                reply(m, 200, "OK");
                if (m.body.contains("wfd_idr_request")) cb.onIdrRequest();
                break;
            case "GET_PARAMETER":
                reply(m, 200, "OK");
                break;
            default:
                reply(m, 501, "Not Implemented");
        }
    }

    private boolean m1Done, m2Done, m3Sent;

    /** M3 only once M1 and M2 are both done: Samsung TVs (SEC-WDH) get confused (wrong CSeq, or they hang up) if the
     *  capability request overtakes their own OPTIONS. */
    private synchronized void maybeM3() throws IOException {
        if (m3Sent || !m1Done || !m2Done || stopped || ended) return;
        m3Sent = true;
        request("GET_PARAMETER", "rtsp://localhost/wfd1.0",
                "wfd_video_formats\r\nwfd_audio_codecs\r\nwfd_client_rtp_ports\r\n", "M3");
    }

    /** Picks the stream from the display's M3 answer: 1280×720p30 if it can, else what WFD makes mandatory. */
    private void choose(String body) {
        int cea = 1;
        params.audio = true;
        params.lpcm = true;
        params.rtpPort = 19000;
        for (String line : body.split("\r?\n")) {
            int c = line.indexOf(':');
            if (c < 0) continue;
            String k = line.substring(0, c).trim().toLowerCase(Locale.ROOT), v = line.substring(c + 1).trim();
            switch (k) {
                case "wfd_video_formats": {
                    String[] t = v.split("\\s+");
                    if (t.length > 4) try { cea = (int) Long.parseLong(t[4], 16); } catch (NumberFormatException ignored) { }
                    break;
                }
                case "wfd_audio_codecs":
                    if (v.equalsIgnoreCase("none")) params.audio = false;
                    else if (v.toUpperCase(Locale.ROOT).contains("AAC")) params.lpcm = false;
                    break;
                case "wfd_client_rtp_ports": {
                    String[] t = v.split("\\s+");
                    if (t.length > 1) try { params.rtpPort = Integer.parseInt(t[1]); } catch (NumberFormatException ignored) { }
                    break;
                }
                default:
            }
        }
        if ((cea & 0x20) != 0) { params.ceaIndex = 5; params.width = 1280; params.height = 720; params.fps = 30; }
        else if ((cea & 0x40) != 0) { params.ceaIndex = 6; params.width = 1280; params.height = 720; params.fps = 60; }
        else { params.ceaIndex = 0; params.width = 640; params.height = 480; params.fps = 60; }
    }

    private void startKeepAlive() {
        keepAlive = new Thread(() -> {
            while (!stopped && !ended) {
                try { Thread.sleep(20000); } catch (InterruptedException e) { return; }
                if (stopped || ended) return;
                try { request("GET_PARAMETER", "rtsp://localhost/wfd1.0", null, "KEEP", "Session: " + session); }
                catch (IOException e) { return; }
            }
        }, "wfd-keepalive");
        keepAlive.setDaemon(true);
        keepAlive.start();
    }

    // ------------------------------------------------------------------ messages

    private static final class Msg {
        boolean response;
        int status, cseq;
        String method = "";
        final Map<String, String> headers = new HashMap<>();
        String body = "";
    }

    private synchronized void request(String method, String url, String body, String kind, String... extra) throws IOException {
        StringBuilder s = new StringBuilder();
        int n = cseq++;
        s.append(method).append(' ').append(url).append(" RTSP/1.0\r\nCSeq: ").append(n).append("\r\n");
        for (String h : extra) s.append(h).append("\r\n");
        if (body != null) {
            s.append("Content-Type: text/parameters\r\nContent-Length: ")
                    .append(body.getBytes(StandardCharsets.UTF_8).length).append("\r\n\r\n").append(body);
        } else {
            s.append("\r\n");
        }
        pending.put(n, kind);
        send(s.toString());
    }

    private synchronized void reply(Msg m, int code, String reason, String... extra) throws IOException {
        StringBuilder s = new StringBuilder();
        s.append("RTSP/1.0 ").append(code).append(' ').append(reason).append("\r\nCSeq: ").append(m.cseq).append("\r\n");
        s.append("Server: GbosCast/1.0\r\n");
        for (String h : extra) s.append(h).append("\r\n");
        s.append("\r\n");
        send(s.toString());
    }

    /** Every RTSP message goes to the log (logcat tag System.out, "wfd>"/"wfd<"): sinks differ, this is how to see why. */
    static void log(String dir, String m) {
        System.out.println("GbosCast wfd" + dir + " " + m.replace("\r\n", " | ").trim());
    }

    private void send(String s) throws IOException {
        log(">", s);
        OutputStream o = out;
        if (o == null) throw new IOException("not connected");
        o.write(s.getBytes(StandardCharsets.UTF_8));
        o.flush();
    }

    private static Msg read(InputStream in) throws IOException {
        String first;
        do { first = line(in); if (first == null) return null; } while (first.isEmpty());
        Msg m = new Msg();
        String[] p = first.split(" ", 3);
        if (p[0].startsWith("RTSP/")) {
            m.response = true;
            try { m.status = Integer.parseInt(p.length > 1 ? p[1] : "0"); } catch (NumberFormatException e) { m.status = 0; }
        } else {
            m.method = p[0].toUpperCase(Locale.ROOT);
        }
        String l;
        while ((l = line(in)) != null && !l.isEmpty()) {
            int c = l.indexOf(':');
            if (c > 0) m.headers.put(l.substring(0, c).trim().toLowerCase(Locale.ROOT), l.substring(c + 1).trim());
        }
        log("<", first + " | " + m.headers);
        try { m.cseq = Integer.parseInt(m.headers.getOrDefault("cseq", "0")); } catch (NumberFormatException e) { m.cseq = 0; }
        int len = 0;
        try { len = Integer.parseInt(m.headers.getOrDefault("content-length", "0")); } catch (NumberFormatException ignored) { }
        if (len > 0 && len < 65536) {
            byte[] b = new byte[len];
            int got = 0;
            while (got < len) {
                int r = in.read(b, got, len - got);
                if (r < 0) return null;
                got += r;
            }
            m.body = new String(b, StandardCharsets.UTF_8);
            log("<", "body: " + m.body);
        }
        return m;
    }

    private static String line(InputStream in) throws IOException {
        ByteArrayOutputStream b = new ByteArrayOutputStream();
        int c;
        while ((c = in.read()) >= 0) {
            if (c == '\n') break;
            if (c != '\r') b.write(c);
            if (b.size() > 8192) break;
        }
        if (c < 0 && b.size() == 0) return null;
        return b.toString("UTF-8");
    }

    // ------------------------------------------------------------------ end

    private void end(String reason, boolean error) {
        log("=", "end: " + reason + " error=" + error);
        if (ended) return;
        ended = true;
        closeAll();
        cb.onEnded(reason, error);
    }

    private void closeAll() {
        try { if (server != null) server.close(); } catch (IOException ignored) { }
        try { if (sock != null) sock.close(); } catch (IOException ignored) { }
        if (keepAlive != null) keepAlive.interrupt();
    }
}
