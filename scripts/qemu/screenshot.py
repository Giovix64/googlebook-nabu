#!/usr/bin/env python3
"""Screenshot dello schermo della VM tramite QMP (screendump).

Uso: screenshot.py [file.png]   (default work/vm/screen.png)
"""
import json
import os
import socket
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
SOCK = os.path.join(ROOT, "work/vm/qmp.sock")
out = os.path.abspath(sys.argv[1] if len(sys.argv) > 1 else os.path.join(ROOT, "work/vm/screen.png"))

s = socket.socket(socket.AF_UNIX)
s.connect(SOCK)
f = s.makefile("rw")


def cmd(c, **args):
    f.write(json.dumps({"execute": c, "arguments": args} if args else {"execute": c}) + "\n")
    f.flush()
    while True:
        r = json.loads(f.readline())
        if "return" in r or "error" in r:
            return r


json.loads(f.readline())  # greeting
cmd("qmp_capabilities")
r = cmd("screendump", filename=out, format="png")
print(out if "return" in r else r)
