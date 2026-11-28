#!/usr/bin/env python3
"""Esegue un comando sul Pad 5 (immagine di diagnostica) via telnet e ne stampa l'output.

Uso: tsh.py 'comando shell' [timeout_secondi]     (host 172.16.42.1, porta 23)
L'output è quello tra due marcatori stampati su righe proprie, così l'eco del
terminale e il prompt non si mescolano al risultato.
"""
import socket
import sys
import time

import os
HOST = os.environ.get("TSH_HOST", "172.16.42.1")
PORT = int(os.environ.get("TSH_PORT", "23"))   # shell di root via adb: TSH_HOST=127.0.0.1 TSH_PORT=2323
A, B = "__GBOS_INIZIO__", "__GBOS_FINE__"


def clean(data):
    out, i = bytearray(), 0
    while i < len(data):
        if data[i] == 255 and i + 2 < len(data):  # sequenze di negoziazione telnet
            i += 3
            continue
        out.append(data[i])
        i += 1
    return out.decode(errors="replace").replace("\r", "")


def main():
    cmd = sys.argv[1]
    timeout = float(sys.argv[2]) if len(sys.argv) > 2 else 60
    s = socket.create_connection((HOST, PORT), timeout=10)
    s.settimeout(0.5)
    time.sleep(0.5)
    try:
        s.recv(65536)
    except socket.timeout:
        pass
    s.sendall(f"echo {A}; {{ {cmd} ; }} 2>&1; echo {B}\n".encode())
    buf, end = "", time.time() + timeout
    while time.time() < end:
        try:
            chunk = s.recv(65536)
            if not chunk:
                break
            buf += clean(chunk)
        except socket.timeout:
            pass
        lines = buf.split("\n")
        if any(ln.strip() == B for ln in lines):
            break
    lines = buf.split("\n")
    try:
        i = next(k for k, ln in enumerate(lines) if ln.strip() == A)
        j = next(k for k, ln in enumerate(lines) if ln.strip() == B and k > i)
        print("\n".join(lines[i + 1:j]))
    except StopIteration:
        print(buf)
    s.close()


if __name__ == "__main__":
    main()
