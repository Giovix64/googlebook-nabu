# Googlebook OS on Xiaomi Pad 5 (nabu)

Google's **Googlebook OS** (the Android 17 desktop OS, codename Aluminium) running on the **Xiaomi Pad 5**
(nabu, Snapdragon 860 / SM8150) — on Google's own signed **GKI 6.12** kernel with **open-source drivers**:
mainline display, touch, Wi-Fi and audio, **Turnip** (Mesa) for the Adreno 640 GPU.

> Experimental hobby project by **Giovix64**, made with the help of an AI assistant.
> Not affiliated with Google, Dell or Xiaomi. Use at your own risk.

**English** · [Italiano](#italiano) · [中文](#中文)

## Status

| Works | Not yet |
|---|---|
| GPU acceleration (Turnip, Vulkan 1.3, ANGLE) | Automatic rotation (sensor DSP is up, sensor client missing) |
| Display 1600×2560 @120 Hz (dual DSI) | Cameras |
| Touch, Xiaomi Smart Pen (pressure, tilt, buttons) | Microphone / headset |
| Pen dock detection + wireless pen charging | Speaker protection DSP (speakers run in direct mode, low volume) |
| Wi-Fi (WCN3990) | Bluetooth audio (untested) |
| Speakers (basic) | |
| Keyboard cover, buttons, lid sensor | |
| Battery gauge + safe charging (SMB5, 4.40 V cap) | |
| "Device helper" app: pen notifications, Rotate and Flashlight quick tiles, default wallpaper | |
| Custom boot animation, Xiaomi Pad 5 device info | |

## Installing

Download **both zip files** of the [latest release](https://github.com/Giovix64/googlebook-nabu/releases/latest)
(part1 + part2), extract them into the same place and open **`installer.html`** from the
`googlebook-nabu-v0.1.0` folder in Google Chrome or Microsoft Edge: a step-by-step web installer
(English, Italiano, 中文) that verifies the files, flashes the tablet over WebUSB and shows the full
installation log. Requirements: unlocked bootloader, battery above 50%.

You can also build the images yourself from the official Googlebook (Dell XPS, `mica`) images — see *Building*.

## Building (overview)

You need a Linux PC, ~100 GB of free space and:

1. the official Googlebook OS images for the Dell XPS Googlebook (`mica`): boot, init_boot, vendor_boot,
   super partitions (system, system_ext, product, system_dlkm, vendor, vendor_dlkm);
2. Android Cuttlefish APEXes (keymint, gatekeeper, gralloc/minigbm, composer, audio, Bluetooth);
3. the stock Xiaomi Pad 5 firmware (HyperOS fastboot ROM) for DSP/GPU/touch/amplifier firmware;
4. Google's Clang r536225, the Android NDK r27c and the Android SDK build tools.

Then:

```bash
scripts/kernel/build_modules.sh      # ACK android16-6.12 + patches/kernel -> nabu modules + DTB
scripts/gpu/build_turnip.sh          # Mesa main + patches/mesa -> Turnip for Android
GBOS_DEBUG_PREINIT=light scripts/nabu/build_nabu.sh   # boot.img, vendor_boot.img, super.img
scripts/release/make_release.sh      # release/googlebook-nabu-<date>/ with installer.html
```

`docs/DEVLOG-it.md` is the full (Italian) development log: every problem found and how it was solved.

## Repository layout

- `patches/kernel/` — 42 patches on Google's ACK (commit `08dd7534bf44`): nabu drivers (panel, touch, LN8000,
  sound card, pen dock, IDT P9418 pen charger, fuel gauge, SMB5 charger with correct PM8150B scaling),
  display dual-DSI active-CTL backport, SLIMbus/pd-mapper/I2C fixes, device tree.
- `patches/mesa/` — Turnip/gralloc fix for minigbm linear buffers.
- `scripts/nabu/` — image builder, pre-init, helper services; `scripts/gpu`, `scripts/wifi`, `scripts/bt`,
  `scripts/audio`, `scripts/pen`, `scripts/bootanim`, `scripts/wallpaper`, `scripts/release`.
- `apps/penstatus/` — the "Device helper" system app (Java, built with plain SDK tools).

---

## Italiano

**Googlebook OS** (il sistema desktop Android 17 di Google, nome in codice Aluminium) sullo **Xiaomi Pad 5**
(nabu, Snapdragon 860), con il kernel **GKI 6.12 firmato da Google** e **driver open source**: display, touch,
Wi-Fi e audio mainline, **Turnip** (Mesa) per la GPU Adreno 640.
Progetto amatoriale e sperimentale di **Giovix64**, realizzato con l'aiuto di un assistente IA. Nessuna
affiliazione con Google, Dell o Xiaomi.

**Installazione:** scarica **entrambi gli zip** dell'[ultima release](https://github.com/Giovix64/googlebook-nabu/releases/latest)
(part1 + part2), estraili nello stesso posto e apri **`installer.html`** dalla cartella `googlebook-nabu-v0.1.0` con Chrome o Edge: guida passo passo (inglese, italiano,
cinese), verifica i file e mostra il log completo dell'installazione. Requisiti: bootloader sbloccato,
batteria oltre il 50%. Il diario di sviluppo completo è in
`docs/DEVLOG-it.md`.

---

## 中文

将 **Googlebook OS**（Google 基于 Android 17 的桌面系统，代号 Aluminium）移植到 **小米平板 5**
（nabu，骁龙 860），使用 **Google 签名的 GKI 6.12 内核** 和 **开源驱动**：主线显示、触控、Wi-Fi、音频驱动，
以及用于 Adreno 640 GPU 的 **Turnip**（Mesa）。
由 **Giovix64** 开发的业余实验项目，在 AI 助手的帮助下完成。与 Google、Dell 或小米无关。

**安装：** 下载[最新发布](https://github.com/Giovix64/googlebook-nabu/releases/latest)中的 **两个 zip 文件**（part1 + part2），
解压到同一位置，然后用 Chrome 或 Edge 打开 `googlebook-nabu-v0.1.0` 文件夹中的 **`installer.html`**：按步骤操作（英语、意大利语、中文），校验文件并显示完整的安装日志。
要求：Bootloader 已解锁，电量高于 50%。
