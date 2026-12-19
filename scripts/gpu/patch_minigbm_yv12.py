#!/usr/bin/env python3
# minigbm (libminigbm_gralloc.so di Cuttlefish), drv_dumb_bo_create_ex, caso YV12 (DRM_FORMAT_YVU420_ANDROID):
# la larghezza veniva allineata a 32 pixel, poi a 64, quindi per un video 1080p Y ha pitch 1088 e i piani di
# colore 544 byte. Turnip (fd6_layout) vuole il pitch di ogni piano multiplo di 64 byte: l'import
# dell'AHardwareBuffer fallisce, Skia non crea l'EGLImage e HWUI va in abort ("Invalid GrBackendTexture"),
# es. Instagram con i video VP9 in TextureView. Allineando a 128 pixel i piani di colore sono multipli di 64 e
# il buffer resta valido per Android (stride Y multiplo di 16, stride colore = stride Y / 2).
#   add w9, w22, #0x1f ; and w22, w9, #0xffffffe0   ->   add w9, w22, #0x7f ; and w22, w9, #0xffffff80
import struct
import sys

p = sys.argv[1]
d = bytearray(open(p, "rb").read())
old = struct.pack("<II", 0x11007EC9, 0x121B6936)
new = struct.pack("<II", 0x1101FEC9, 0x12196136)
if d.count(new) == 1 and d.count(old) == 0:
    print("  minigbm: YV12 già allineato a 128 pixel")
    sys.exit(0)
assert d.count(old) == 1, "sequenza di allineamento YV12 non trovata una sola volta"
i = d.find(old)
d[i:i + 8] = new
open(p, "wb").write(d)
print(f"  minigbm: YV12 allineato a 128 pixel (offset {i:#x})")
