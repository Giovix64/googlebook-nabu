#!/usr/bin/env python3
"""Riceve sul PC il log del kernel del Pad 5 (pre-init di debug).

Il tablet ascolta su 172.16.42.1:6000 (UFW sul PC blocca le connessioni in ingresso,
quindi è il PC a collegarsi) e accoda tutto in work/nabu-android/kmsg.log.

Una connessione NON va mai chiusa per silenzio: dopo il cambio di radice Android cancella il
ramdisk (e busybox), quindi sul tablet non si può riaprire lo streaming. La si chiude solo
quando sparisce l'interfaccia USB del PC con 172.16.42.2, cioè quando il tablet si riavvia.
"""
import datetime
import os
import socket
import subprocess
import time

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
LOG = os.path.join(ROOT, "work/nabu-android/kmsg.log")


def usb_iface_present():
    out = subprocess.run(["ip", "-4", "-o", "addr"], capture_output=True, text=True).stdout
    return "172.16.42.2/" in out


while True:
    try:
        c = socket.create_connection(("172.16.42.1", 6000), timeout=1)
    except OSError:
        time.sleep(0.3)
        continue
    c.settimeout(2)
    with open(LOG, "a") as f:
        f.write(f"\n===== connessione alle {datetime.datetime.now():%H:%M:%S} =====\n")
        f.flush()
        while True:
            try:
                data = c.recv(65536)
                if not data:
                    break
                f.write(data.decode(errors="replace"))
                f.flush()
            except socket.timeout:
                if not usb_iface_present():
                    break
            except OSError:
                break
        f.write(f"\n===== fine connessione alle {datetime.datetime.now():%H:%M:%S} =====\n")
    c.close()
