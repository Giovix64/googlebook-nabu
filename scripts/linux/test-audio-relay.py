#!/usr/bin/env python3
"""Host smoke test: run as non-root with the native relay binary as argument."""
import os
import socket
import subprocess
import sys
import tempfile
import time
from pathlib import Path

binary = str(Path(sys.argv[1]).resolve(strict=True))
uid = os.getuid()
assert uid > 0
pcm = bytes(range(256)) * 15

with tempfile.TemporaryDirectory() as tmp, socket.socket(socket.AF_UNIX) as server:
    name = f'gbos-audio-test-{os.getpid()}'
    server.bind('\0' + name)
    server.listen()
    server.settimeout(2)
    fifo = tmp + '/pcm'
    os.mkfifo(fifo, 0o600)
    with open(fifo, 'r+b', buffering=0) as writer:
        def launch(peer):
            return subprocess.Popen([binary, fifo, name, str(peer)])

        def receive():
            conn, _ = server.accept()
            with conn:
                conn.settimeout(2)
                assert conn.makefile('rb').read(len(pcm)) == pcm

        wrong = launch(uid + 1)
        try:
            writer.write(pcm)
            conn, _ = server.accept()
            with conn:
                conn.settimeout(2)
                assert conn.recv(1) == b''
        finally:
            wrong.terminate()
            wrong.wait(timeout=2)
        relay = launch(uid)
        try:
            writer.write(pcm)
            receive()
            # No receiver drains the socket while Linux keeps writing.
            for _ in range(24):
                writer.write(pcm)
                time.sleep(0.01)
            with server.accept()[0] as stalled:
                stalled.settimeout(2)
                while stalled.recv(8192):
                    pass
            # The closed peer must not kill the relay.
            assert relay.poll() is None
            # Test reconnect against a new listener with an empty backlog.
            server.close()
            with socket.socket(socket.AF_UNIX) as replacement:
                replacement.bind('\0' + name)
                replacement.listen()
                replacement.settimeout(2)
                for _ in range(5):
                    writer.write(pcm)
                    time.sleep(0.12)
                with replacement.accept()[0] as conn:
                    conn.settimeout(2)
                    assert conn.makefile('rb').read(len(pcm)) == pcm
        finally:
            relay.terminate()
            relay.wait(timeout=2)
print('PCM, peer UID, backpressure and reconnect: OK')
