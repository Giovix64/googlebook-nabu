package com.gbos.penstatus;

import android.media.AudioAttributes;
import android.media.AudioFormat;
import android.media.AudioTrack;
import android.net.LocalServerSocket;
import android.net.LocalSocket;
import android.os.Process;
import android.os.SystemClock;
import android.util.Log;
import java.io.DataInputStream;
import java.io.IOException;

/** Receives only Debian playback, on a private, UID-checked local connection. */
final class LinuxAudio implements AutoCloseable {
    private final LocalServerSocket server;
    private LocalSocket client;
    private boolean closed;

    LinuxAudio() throws IOException {
        server = new LocalServerSocket("gbos-linux-audio-" + Process.myUid());
        new Thread(this::listen, "gbos-linux-audio").start();
    }

    private void listen() {
        while (true) {
            try (LocalSocket socket = server.accept()) {
                synchronized (this) {
                    if (closed) return;
                    client = socket;
                }
                if (socket.getPeerCredentials().getUid() == 5900) play(socket);
            } catch (IOException | RuntimeException e) {
                synchronized (this) {
                    if (closed) return;
                }
                Log.w("GbosLinuxAudio", "Playback connection ended", e);
                SystemClock.sleep(250);
            } finally {
                synchronized (this) { client = null; }
            }
        }
    }

    private static void play(LocalSocket socket) throws IOException {
        socket.setSoTimeout(1000);
        DataInputStream input = new DataInputStream(socket.getInputStream());
        byte[] pcm = new byte[3840];
        AudioTrack track = null;
        try {
            while (true) {
                try { input.readFully(pcm); }
                catch (java.io.EOFException e) { return; }
                if (track == null) {
                    AudioFormat format = new AudioFormat.Builder().setSampleRate(48000)
                            .setChannelMask(AudioFormat.CHANNEL_OUT_STEREO)
                            .setEncoding(AudioFormat.ENCODING_PCM_16BIT).build();
                    int min = AudioTrack.getMinBufferSize(48000, AudioFormat.CHANNEL_OUT_STEREO,
                            AudioFormat.ENCODING_PCM_16BIT);
                    track = new AudioTrack.Builder().setAudioFormat(format)
                            .setAudioAttributes(new AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_MEDIA).build())
                            .setBufferSizeInBytes(Math.max(7680, min)).setTransferMode(AudioTrack.MODE_STREAM).build();
                    track.play();
                }
                long deadline = SystemClock.elapsedRealtime() + 100;
                for (int offset = 0; offset < pcm.length;) {
                    int n = track.write(pcm, offset, pcm.length - offset, AudioTrack.WRITE_NON_BLOCKING);
                    if (n < 0 || SystemClock.elapsedRealtime() >= deadline) return;
                    offset += n;
                    if (n == 0) SystemClock.sleep(5);
                }
            }
        } finally {
            if (track != null) track.release();
        }
    }

    @Override public synchronized void close() {
        closed = true;
        try { server.close(); } catch (IOException ignored) { }
        if (client != null) try { client.close(); } catch (IOException ignored) { }
    }
}
