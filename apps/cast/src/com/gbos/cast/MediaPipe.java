package com.gbos.cast;

import android.content.Context;
import android.hardware.display.DisplayManager;
import android.hardware.display.VirtualDisplay;
import android.media.AudioAttributes;
import android.media.AudioFormat;
import android.media.AudioManager;
import android.media.AudioPlaybackCaptureConfiguration;
import android.media.AudioRecord;
import android.media.MediaCodec;
import android.media.MediaCodecInfo;
import android.media.MediaFormat;
import android.media.projection.MediaProjection;
import android.os.Bundle;
import android.util.Log;
import android.view.Surface;
import java.nio.ByteBuffer;

/**
 * Screen and sound for the display: the MediaProjection mirror goes into an H.264 encoder (Constrained Baseline, the
 * profile every Miracast display decodes), the sound into AAC (or stays PCM for LPCM displays), and both into the
 * {@link TsMux} with timestamps on one clock (System.nanoTime, the clock of the screen frames).
 *
 * Sound: an audio policy (system API, privileged app) takes media, game and unknown usages away from the speakers
 * and gives them to us, so the tablet goes quiet while it casts, like a real Miracast source. If the policy can't be
 * registered, playback capture records the same sounds while they keep playing on the tablet; with neither, silence
 * (the display still expects the audio stream it agreed to).
 */
final class MediaPipe {
    private static final String TAG = "GbosCast";
    static final int RATE = 48000;
    private static final long DELAY_US = 100_000;      // PTS ahead of the PCR: the display's buffer (200 ms felt slow, 13/12)

    private final Context ctx;
    private final MediaProjection projection;
    private final TsMux mux;
    private final WfdSession.Params p;
    private final long t0 = System.nanoTime() / 1000;
    private volatile boolean running = true;

    private MediaCodec venc, aenc;
    private VirtualDisplay vd;
    private Surface input;
    private AudioRecord rec;
    private Object policy;          // android.media.audiopolicy.AudioPolicy (system API, by reflection)
    private Thread vThread, aThread, aOutThread;
    private byte[] csd;
    volatile String soundMode = "";
    volatile int frames;

    MediaPipe(Context ctx, MediaProjection projection, TsMux mux, WfdSession.Params p) {
        this.ctx = ctx;
        this.projection = projection;
        this.mux = mux;
        this.p = p;
    }

    long now90() { return (System.nanoTime() / 1000 - t0) * 9 / 100; }

    private long pts90(long us) { return (us - t0 + DELAY_US) * 9 / 100; }

    void start() throws Exception {
        startVideo();
        if (p.audio) startAudio();
    }

    void requestIdr() {
        MediaCodec e = venc;
        if (e == null) return;
        Bundle b = new Bundle();
        b.putInt(MediaCodec.PARAMETER_KEY_REQUEST_SYNC_FRAME, 0);
        try { e.setParameters(b); } catch (Exception ignored) { }
    }

    // ------------------------------------------------------------------ video

    private void startVideo() throws Exception {
        MediaFormat f = MediaFormat.createVideoFormat(MediaFormat.MIMETYPE_VIDEO_AVC, p.width, p.height);
        f.setInteger(MediaFormat.KEY_COLOR_FORMAT, MediaCodecInfo.CodecCapabilities.COLOR_FormatSurface);
        f.setInteger(MediaFormat.KEY_BIT_RATE, p.width >= 1280 ? 6_000_000 : 3_000_000);
        f.setInteger(MediaFormat.KEY_FRAME_RATE, p.fps);
        f.setInteger(MediaFormat.KEY_CAPTURE_RATE, p.fps);
        f.setInteger(MediaFormat.KEY_I_FRAME_INTERVAL, 1);
        f.setLong(MediaFormat.KEY_REPEAT_PREVIOUS_FRAME_AFTER, 1_000_000L / p.fps * 3);
        // From the richest setup to the bare one, a fresh encoder each time (one that failed configure() is unusable):
        // the tablet's software encoder (c2.android.avc.encoder) rejected CBP + level 3.1 (13/12, Samsung test)
        Exception last = null;
        for (int step = 0; step < 4 && venc == null; step++) {
            MediaFormat g = MediaFormat.createVideoFormat(MediaFormat.MIMETYPE_VIDEO_AVC, p.width, p.height);
            for (String k : new String[] {MediaFormat.KEY_COLOR_FORMAT, MediaFormat.KEY_BIT_RATE, MediaFormat.KEY_FRAME_RATE,
                    MediaFormat.KEY_I_FRAME_INTERVAL}) g.setInteger(k, f.getInteger(k));
            if (step < 3) g.setLong(MediaFormat.KEY_REPEAT_PREVIOUS_FRAME_AFTER, 1_000_000L / p.fps * 3);
            if (step < 2) {
                g.setInteger(MediaFormat.KEY_PROFILE, step == 0 ? MediaCodecInfo.CodecProfileLevel.AVCProfileConstrainedBaseline
                        : MediaCodecInfo.CodecProfileLevel.AVCProfileBaseline);
            }
            if (step == 0) {
                g.setInteger(MediaFormat.KEY_LEVEL, p.fps > 30 || p.width > 1280 ? MediaCodecInfo.CodecProfileLevel.AVCLevel32
                        : MediaCodecInfo.CodecProfileLevel.AVCLevel31);
                g.setInteger(MediaFormat.KEY_PRIORITY, 0);
                g.setInteger(MediaFormat.KEY_LATENCY, 1);            // hand out each frame at once
                g.setInteger(MediaFormat.KEY_MAX_B_FRAMES, 0);
            }
            MediaCodec c = MediaCodec.createEncoderByType(MediaFormat.MIMETYPE_VIDEO_AVC);
            try {
                c.configure(g, null, null, MediaCodec.CONFIGURE_FLAG_ENCODE);
                venc = c;
                Log.i(TAG, "video encoder " + c.getName() + " step " + step + ": " + g);
            } catch (Exception e) {
                Log.w(TAG, "encoder setup " + step + " refused: " + g, e);
                c.release();
                last = e;
            }
        }
        if (venc == null) throw last;
        input = venc.createInputSurface();
        venc.start();
        int dpi = ctx.getResources().getDisplayMetrics().densityDpi;
        vd = projection.createVirtualDisplay("Screen cast", p.width, p.height, Math.max(160, dpi * p.width / 2560),
                DisplayManager.VIRTUAL_DISPLAY_FLAG_AUTO_MIRROR, input, null, null);
        vThread = new Thread(this::videoLoop, "cast-video");
        vThread.setPriority(Thread.MAX_PRIORITY);
        vThread.start();
    }

    private static final byte[] AUD = {0, 0, 0, 1, 0x09, (byte) 0xF0};

    private void videoLoop() {
        MediaCodec.BufferInfo info = new MediaCodec.BufferInfo();
        byte[] au = new byte[512 * 1024];
        while (running) {
            int i;
            try { i = venc.dequeueOutputBuffer(info, 20000); } catch (Exception e) { break; }
            if (i < 0) continue;
            ByteBuffer b = venc.getOutputBuffer(i);
            if (b != null && info.size > 0) {
                b.position(info.offset);
                b.limit(info.offset + info.size);
                if ((info.flags & MediaCodec.BUFFER_FLAG_CODEC_CONFIG) != 0) {
                    csd = new byte[info.size];
                    b.get(csd);
                } else {
                    boolean key = (info.flags & MediaCodec.BUFFER_FLAG_KEY_FRAME) != 0;
                    boolean addCsd = key && csd != null && !startsWithSps(b, info.offset);
                    int need = AUD.length + (addCsd ? csd.length : 0) + info.size;
                    if (need > au.length) au = new byte[need + 65536];
                    int n = 0;
                    System.arraycopy(AUD, 0, au, 0, AUD.length); n += AUD.length;
                    if (addCsd) { System.arraycopy(csd, 0, au, n, csd.length); n += csd.length; }
                    b.get(au, n, info.size); n += info.size;
                    long now = now90();
                    mux.video(au, n, pts90(info.presentationTimeUs), key, now);
                    frames++;
                }
            }
            try { venc.releaseOutputBuffer(i, false); } catch (Exception e) { break; }
        }
    }

    private static boolean startsWithSps(ByteBuffer b, int off) {
        // 00 00 00 01 67 or 00 00 01 67
        int z = 0, i = off;
        while (i < b.limit() && b.get(i) == 0) { z++; i++; }
        return z >= 2 && i + 1 < b.limit() && b.get(i) == 1 && (b.get(i + 1) & 0x1F) == 7;
    }

    // ------------------------------------------------------------------ audio

    private void startAudio() {
        rec = policyRecord();
        if (rec != null) soundMode = "policy";
        if (rec == null) {
            try {
                AudioPlaybackCaptureConfiguration c = new AudioPlaybackCaptureConfiguration.Builder(projection)
                        .addMatchingUsage(AudioAttributes.USAGE_MEDIA).addMatchingUsage(AudioAttributes.USAGE_GAME)
                        .addMatchingUsage(AudioAttributes.USAGE_UNKNOWN).build();
                rec = new AudioRecord.Builder().setAudioPlaybackCaptureConfig(c)
                        .setAudioFormat(new AudioFormat.Builder().setSampleRate(RATE)
                                .setEncoding(AudioFormat.ENCODING_PCM_16BIT).setChannelMask(AudioFormat.CHANNEL_IN_STEREO).build())
                        .setBufferSizeInBytes(RATE * 4 / 10).build();   // 100 ms
                soundMode = "capture";
            } catch (Exception e) {
                Log.w(TAG, "playback capture unavailable", e);
                rec = null;
                soundMode = "silence";
            }
        }
        try {
            if (!p.lpcm) {
                MediaFormat f = MediaFormat.createAudioFormat(MediaFormat.MIMETYPE_AUDIO_AAC, RATE, 2);
                f.setInteger(MediaFormat.KEY_AAC_PROFILE, MediaCodecInfo.CodecProfileLevel.AACObjectLC);
                f.setInteger(MediaFormat.KEY_BIT_RATE, 192000);
                f.setInteger(MediaFormat.KEY_MAX_INPUT_SIZE, 8192);
                aenc = MediaCodec.createEncoderByType(MediaFormat.MIMETYPE_AUDIO_AAC);
                aenc.configure(f, null, null, MediaCodec.CONFIGURE_FLAG_ENCODE);
                aenc.start();
                aOutThread = new Thread(this::aacOutLoop, "cast-aac");
                aOutThread.start();
            }
        } catch (Exception e) {
            Log.w(TAG, "AAC encoder", e);
            aenc = null;
        }
        if (rec != null) {
            try { rec.startRecording(); } catch (Exception e) { Log.w(TAG, "record", e); rec.release(); rec = null; soundMode = "silence"; }
        }
        aThread = new Thread(this::audioInLoop, "cast-audio");
        aThread.setPriority(Thread.MAX_PRIORITY);
        aThread.start();
    }

    /** Audio policy mix with loop-back routing (system API): the sound leaves the speakers and comes to us. */
    private AudioRecord policyRecord() {
        try {
            AudioManager am = ctx.getSystemService(AudioManager.class);
            Class<?> ruleB = Class.forName("android.media.audiopolicy.AudioMixingRule$Builder");
            Class<?> ruleC = Class.forName("android.media.audiopolicy.AudioMixingRule");
            Class<?> mixB = Class.forName("android.media.audiopolicy.AudioMix$Builder");
            Class<?> mixC = Class.forName("android.media.audiopolicy.AudioMix");
            Class<?> polB = Class.forName("android.media.audiopolicy.AudioPolicy$Builder");
            Class<?> polC = Class.forName("android.media.audiopolicy.AudioPolicy");
            Object rb = ruleB.getConstructor().newInstance();
            java.lang.reflect.Method addRule = ruleB.getMethod("addRule", AudioAttributes.class, int.class);
            int matchUsage = ruleC.getField("RULE_MATCH_ATTRIBUTE_USAGE").getInt(null);
            for (int u : new int[] {AudioAttributes.USAGE_MEDIA, AudioAttributes.USAGE_GAME, AudioAttributes.USAGE_UNKNOWN}) {
                addRule.invoke(rb, new AudioAttributes.Builder().setUsage(u).build(), matchUsage);
            }
            Object rule = ruleB.getMethod("build").invoke(rb);
            Object mb = mixB.getConstructor(ruleC).newInstance(rule);
            mixB.getMethod("setFormat", AudioFormat.class).invoke(mb, new AudioFormat.Builder().setSampleRate(RATE)
                    .setEncoding(AudioFormat.ENCODING_PCM_16BIT).setChannelMask(AudioFormat.CHANNEL_OUT_STEREO).build());
            mixB.getMethod("setRouteFlags", int.class).invoke(mb, mixC.getField("ROUTE_FLAG_LOOP_BACK").getInt(null));
            Object mix = mixB.getMethod("build").invoke(mb);
            Object pb = polB.getConstructor(Context.class).newInstance(ctx);
            polB.getMethod("addMix", mixC).invoke(pb, mix);
            Object pol = polB.getMethod("build").invoke(pb);
            int r = (int) AudioManager.class.getMethod("registerAudioPolicy", polC).invoke(am, pol);
            if (r != 0) { Log.w(TAG, "registerAudioPolicy " + r); return null; }
            policy = pol;
            return (AudioRecord) polC.getMethod("createAudioRecordSink", mixC).invoke(pol, mix);
        } catch (Throwable e) {
            Log.w(TAG, "audio policy unavailable", e);
            unregisterPolicy();
            return null;
        }
    }

    private void unregisterPolicy() {
        if (policy == null) return;
        try {
            Class<?> polC = Class.forName("android.media.audiopolicy.AudioPolicy");
            AudioManager.class.getMethod("unregisterAudioPolicy", polC).invoke(ctx.getSystemService(AudioManager.class), policy);
        } catch (Throwable ignored) { }
        policy = null;
    }

    /** 10 ms blocks (480 frames): LPCM goes straight to the mux, AAC through the encoder (1024 frames per AAC frame). */
    private void audioInLoop() {
        final int frames = 480, bytes = frames * 4;
        byte[] pcm = new byte[bytes];
        byte[] be = new byte[bytes];
        long sent = 0;                         // frames handed on: timestamps follow the sample count
        long start = -1;
        while (running) {
            int got;
            if (rec != null) {
                got = rec.read(pcm, 0, bytes);
                if (got <= 0) { sleep(5); continue; }
            } else {
                // silence at the real-time pace
                long due = start < 0 ? 0 : start + sent * 1_000_000L / RATE;
                long wait = due - System.nanoTime() / 1000;
                if (wait > 0) sleep(wait / 1000);
                java.util.Arrays.fill(pcm, (byte) 0);
                got = bytes;
            }
            long nowUs = System.nanoTime() / 1000;
            if (start < 0) start = nowUs - (long) (got / 4) * 1_000_000L / RATE;
            long ptsUs = start + sent * 1_000_000L / RATE;
            // keep the sample clock near the wall clock (capture can stall): resync if it drifts by more than 60 ms
            if (Math.abs(ptsUs + (long) (got / 4) * 1_000_000L / RATE - nowUs) > 60_000) {
                start = nowUs - (long) (got / 4) * 1_000_000L / RATE - sent * 1_000_000L / RATE;
                ptsUs = start + sent * 1_000_000L / RATE;
            }
            sent += got / 4;
            if (p.lpcm) {
                for (int i = 0; i + 1 < got; i += 2) { be[i] = pcm[i + 1]; be[i + 1] = pcm[i]; }
                mux.audio(be, got, pts90(ptsUs), now90());
            } else if (aenc != null) {
                try {
                    int ii = aenc.dequeueInputBuffer(20000);
                    if (ii >= 0) {
                        ByteBuffer ib = aenc.getInputBuffer(ii);
                        ib.clear();
                        ib.put(pcm, 0, got);
                        aenc.queueInputBuffer(ii, 0, got, ptsUs, 0);
                    }
                } catch (Exception e) { break; }
            }
        }
    }

    private void aacOutLoop() {
        MediaCodec.BufferInfo info = new MediaCodec.BufferInfo();
        byte[] frame = new byte[8192];
        while (running) {
            int i;
            try { i = aenc.dequeueOutputBuffer(info, 20000); } catch (Exception e) { break; }
            if (i < 0) continue;
            ByteBuffer b = aenc.getOutputBuffer(i);
            if (b != null && info.size > 0 && (info.flags & MediaCodec.BUFFER_FLAG_CODEC_CONFIG) == 0) {
                int len = info.size + 7;
                if (len > frame.length) frame = new byte[len];
                adts(frame, len);
                b.position(info.offset);
                b.limit(info.offset + info.size);
                b.get(frame, 7, info.size);
                mux.audio(frame, len, pts90(info.presentationTimeUs), now90());
            }
            try { aenc.releaseOutputBuffer(i, false); } catch (Exception e) { break; }
        }
    }

    /** ADTS header: MPEG-4 AAC LC, 48 kHz (index 3), 2 channels, no CRC. */
    private static void adts(byte[] h, int len) {
        h[0] = (byte) 0xFF;
        h[1] = (byte) 0xF1;
        h[2] = (byte) ((1 << 6) | (3 << 2) | (2 >> 2));
        h[3] = (byte) (((2 & 3) << 6) | (len >> 11));
        h[4] = (byte) ((len >> 3) & 0xFF);
        h[5] = (byte) (((len & 7) << 5) | 0x1F);
        h[6] = (byte) 0xFC;
    }

    private static void sleep(long ms) {
        try { Thread.sleep(Math.max(1, ms)); } catch (InterruptedException ignored) { }
    }

    // ------------------------------------------------------------------ stop

    void stop() {
        running = false;
        for (Thread t : new Thread[] {vThread, aThread, aOutThread}) {
            if (t != null) try { t.join(500); } catch (InterruptedException ignored) { }
        }
        if (vd != null) vd.release();
        if (rec != null) { try { rec.stop(); } catch (Exception ignored) { } rec.release(); }
        unregisterPolicy();
        for (MediaCodec c : new MediaCodec[] {venc, aenc}) {
            if (c == null) continue;
            try { c.stop(); } catch (Exception ignored) { }
            c.release();
        }
        if (input != null) input.release();
    }
}
