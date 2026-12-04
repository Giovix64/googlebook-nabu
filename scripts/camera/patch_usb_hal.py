#!/usr/bin/env python3
"""Orientamento delle fotocamere nell'HAL webcam di Googlebook (android.hardware.camera.provider-usb-service.android-desktop).

L'HAL dichiara sempre android.sensor.orientation = 0 (il suo txtpb non ha un campo per l'orientamento). Il pannello
del Pad 5 è verticale (rotazione 0 = verticale) e le fotocamere sono orizzontali: con 0 l'app Fotocamera girava
l'anteprima di 90°. Qui il valore scritto per il tag 0xE000E diventa 90 (giusto per anteriore e posteriore, provato
il 04/12 con l'app Fotocamera in orizzontale e in verticale).

Il codice cercato è:  mov w2, #0xe000e ; mov w3, wzr ; bl <set_i32>   ->   mov w3, #90
Uso: patch_usb_hal.py <binario>   (modifica sul posto; fallisce se il codice non è quello atteso o è già modificato)
"""
import struct
import sys

MOV_W2_TAG = 0x320F8BE2   # mov w2, #0xe000e
MOV_W3_ZR = 0x2A1F03E3    # mov w3, wzr
MOV_W3_90 = 0x52800B43    # mov w3, #90

path = sys.argv[1]
d = bytearray(open(path, 'rb').read())
hits = []
for off in range(0, len(d) - 12, 4):
    a, b, c = struct.unpack_from('<III', d, off)
    if a == MOV_W2_TAG and (c >> 26) == 0b100101:   # bl
        hits.append((off, b))
if len(hits) != 1:
    sys.exit(f'atteso 1 punto con il tag 0xE000E, trovati {len(hits)}')
off, ins = hits[0]
if ins == MOV_W3_90:
    print('già modificato'); sys.exit(0)
if ins != MOV_W3_ZR:
    sys.exit(f'istruzione inattesa {ins:#x} a {off + 4:#x}')
struct.pack_into('<I', d, off + 4, MOV_W3_90)
open(path, 'wb').write(d)
print(f'orientamento 90 scritto a {off + 4:#x}')
