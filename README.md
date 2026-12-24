# Googlebook OS on Xiaomi Pad 5 (nabu)

Google's **Googlebook OS** (the Android 17 desktop OS) running on the **Xiaomi Pad 5** (nabu, Snapdragon 860 /
SM8150), on Google's **GKI 6.12** kernel with **open-source drivers**: mainline display, touch, Wi-Fi and audio,
and **Turnip** (Mesa) for the Adreno 640 GPU. Latest version: **1.5** (stable).

> Experimental hobby project by **Giovix64**, made with the help of an AI assistant.
> Not affiliated with Google, Dell or Xiaomi. Use at your own risk.
> Googlebook OS is proprietary Google software: this repository holds the scripts and patches to build the port,
> not prebuilt system images.

**English** · [Italiano](#italiano) · [中文](#中文)

## Download and install

**[⬇ Download (MEGA folder)](https://bit.ly/googlebookosnabufolder)** — the same link is in every
[GitHub release](https://github.com/Giovix64/googlebook-nabu/releases/latest).

1. In the MEGA folder, download the zip of the latest version (`googlebook-nabu-v<version>`). If it comes in two
   parts (`part1` and `part2`), download both.
2. Extract it (both parts into the same place): you get one folder `googlebook-nabu-v<version>`.
3. Open **`installer.html`** from that folder in **Google Chrome** or **Microsoft Edge** and follow the steps
   (English / Italiano / 中文). It checks the files, flashes the tablet over USB from the browser and shows the full
   log. **Clean install** erases all data; **Update** keeps it.

Requirements: unlocked bootloader, battery above 50%, a USB cable. Nothing else to install on the PC.

**Already on Googlebook OS?** Update right from the tablet: **Device helper > System update**. Updates are small
(incremental) whenever possible. Choose the channel there: **Stable**, **Experimental** (versions ending in `E`) or
**Not tested** (`NT`, newest fixes first). The update screen lists what each version fixes and its known problems.

## What works

- **Graphics:** GPU acceleration (Turnip, Vulkan 1.3, ANGLE), 1600×2560 display at 120 or 60 Hz
- **Input:** touch, Xiaomi Smart Pen (pressure, tilt, button shortcuts for Magic Pointer, Circle to Search, Gemini…),
  wireless pen charging, keyboard cover, auto-rotate, auto-brightness
- **Connectivity:** Wi-Fi, Wi-Fi Direct, Bluetooth (audio too; stays connected with the screen off)
- **Screen cast (Miracast):** show the tablet on a TV or a Miracast adapter with the Screen cast app or its Quick
  Settings tile (720p, sound on the TV; tested with a Samsung TV)
- **Sound and cameras:** four speakers in stereo (no crackling since 1.0.19), built-in microphones, front and rear cameras with autofocus
- **Battery:** accurate battery level (Xiaomi's battery profile), fast USB-C PD charging at 9 V, faster USB-A
  charging, temperature guard
- **Linux:** Debian 13 next to Android, Linux apps in their own windows, Flathub in GNOME Software, GPU and multitouch
- **System:** over-the-air updates with channels, optional root (KernelSU Next, off by default), Settings for tablet
  and the Device helper app

**Known problems:** rarely Bluetooth stays on "Turning on…" after startup; cameras are ready a few seconds after
startup; with Screen cast, apps that block screen sharing (like Netflix) show a black picture. Wired headsets are
not fully tested. Full list:
[`docs/known-issues.json`](docs/known-issues.json); what changed in each version:
[`docs/CHANGELOG-en.md`](docs/CHANGELOG-en.md).

## Building (overview)

You need a Linux PC with ~100 GB of free space, the official Googlebook OS images for the Dell XPS Googlebook
(`mica`), the stock Xiaomi Pad 5 firmware (for DSP/GPU/touch/amplifier firmware), Google's Clang r536225, the
Android NDK r27c and the SDK build tools.

```bash
scripts/kernel/build_flathub_kernel.sh modules   # GKI android16-6.12 + patches -> nabu modules (signed) + DTB
scripts/gpu/build_turnip.sh                       # Mesa + patches/mesa -> Turnip for Android
scripts/nabu/build_nabu.sh                        # boot.img, vendor_boot.img, super.img
scripts/release/make_release.sh                   # release folder with installer.html
```

New versions are built on top of the previous release with `scripts/release/patch_release.sh` and a hook in
`scripts/release/hooks/` (one per version, with the exact command in its header), then published with
`scripts/update/publish.sh` (signed update pointers, incremental packages).

## Repository layout

- `patches/kernel/` — patches on Google's ACK android16-6.12: nabu drivers (panel, touch, LN8000, sound card,
  speakers, pen dock, wireless pen charger, fuel gauge, SMB5 charger), display, SLIMbus, cameras, device tree.
- `patches/proposals/` — newer kernel changes, one diff each: 9 V PD charging, battery profile, Wi-Fi Direct,
  USB-A charging current.
- `patches/mesa/`, `patches/libcamera/` — GPU and camera userspace fixes.
- `scripts/` — image builder (`nabu/`), kernel, GPU, Wi-Fi, Bluetooth, audio, sensors, pen, Linux, root, release and
  update tooling; `scripts/debug/gbos-charge-log.sh` records a charging log for bug reports.
- `apps/` — the **Device helper** system app (`penstatus/`: setup, System update, Settings for tablet) and the Linux
  windows app.
- `docs/` — changelog, known issues, roadmap and the development logs (`DEVLOG-it.md`, `HANDOFF.md`, in Italian).

## Credits

Most of the code that talks to the hardware comes from the community. This port stands on their work:

- **[sm8150-mainline](https://github.com/sm8150-mainline) and [postmarketOS](https://postmarketos.org)** — mainline
  Linux support for Snapdragon 855/860 and the Xiaomi Pad 5.
- **[atria0/linux-xiaomi-nabu](https://github.com/atria0/linux-xiaomi-nabu)** (`nabu/6.14.11`) — the nabu drivers and
  device tree that we ported to Google's 6.12 kernel (panel, touch, chargers, sound, pen and more).
- **[CFM880](https://github.com/CFM880)** — the camera kernel drivers
  ([nabu-camera](https://github.com/CFM880/nabu-camera): CAMSS, CCI, sensors, autofocus) and the research on
  SM8150 deep sleep (platform "mem" suspend into the AOSS sleep state), which we are adapting (in testing).
- **[Harshit Jain (dev-harsh1998)](https://github.com/dev-harsh1998)** — the Android kernel port of that deep sleep
  stack ([nabu-ack](https://github.com/dev-harsh1998/nabu-ack)), our reference for it.
- **[linux-msm](https://github.com/linux-msm)** — hexagonrpc and qrtr, used for the sensors.
- **[libcamera](https://libcamera.org)** and **[Mesa](https://mesa3d.org)** (Turnip) — camera and GPU userspace.
- **Contributors:** [enggivier](https://github.com/enggivier) (Indonesian translation),
  [fikriazhr](https://github.com/fikriazhr) (speaker, microphone and sensor reference data), and everyone who tests and
  reports bugs on Telegram and GitHub.

What this project adds: Googlebook OS and its vendor adapted to the tablet, the integration in Android (cameras as
a virtual webcam, audio, Bluetooth, sensors), the Device helper app, OTA updates, Linux integration and screen cast.

---

## Italiano

**Googlebook OS** (il sistema desktop Android 17 di Google) sullo **Xiaomi Pad 5** (nabu, Snapdragon 860), con il
kernel **GKI 6.12** di Google e **driver open source** (display, touch, Wi-Fi e audio mainline, **Turnip** per la GPU).
Ultima versione: **1.5** (stabile), con la trasmissione dello schermo su TV (Miracast). Progetto amatoriale e sperimentale di **Giovix64**, realizzato con l'aiuto di un
assistente IA. Nessuna affiliazione con Google, Dell o Xiaomi.

**[⬇ Download (cartella MEGA)](https://bit.ly/googlebookosnabufolder)**

1. Nella cartella MEGA scarica lo zip dell'ultima versione (`googlebook-nabu-v<versione>`); se è diviso in due parti
   (`part1` e `part2`), scaricale entrambe.
2. Estrailo (le due parti nello stesso posto): ottieni la cartella `googlebook-nabu-v<versione>`.
3. Apri **`installer.html`** con **Google Chrome** o **Microsoft Edge** e segui i passi: controlla i file, installa
   via USB dal browser e mostra il log completo. **Installazione pulita** cancella i dati, **Aggiornamento** li tiene.

Requisiti: bootloader sbloccato, batteria oltre il 50%, un cavo USB. Se hai già Googlebook OS, aggiorna dal tablet:
**Device helper > System update** (canali Stable, Experimental e Not tested).

Ringraziamenti: gran parte dei driver viene dalla community (sm8150-mainline, postmarketOS, atria0, CFM880, Harshit
Jain e altri): vedi [Credits](#credits).

---

## 中文

将 **Googlebook OS**（Google 基于 Android 17 的桌面系统）移植到 **小米平板 5**（nabu，骁龙 860），使用 Google 的
**GKI 6.12 内核** 和 **开源驱动**（主线显示、触控、Wi-Fi、音频，GPU 使用 **Turnip**）。最新版本：**1.5**（稳定版），支持无线投屏到电视（Miracast）。
由 **Giovix64** 开发的业余实验项目，在 AI 助手的帮助下完成。与 Google、Dell 或小米无关。

**[⬇ 下载（MEGA 文件夹）](https://bit.ly/googlebookosnabufolder)**

1. 在 MEGA 文件夹中下载最新版本的 zip（`googlebook-nabu-v<版本>`）；如果分为两部分（`part1` 和 `part2`），请都下载。
2. 解压（两部分解压到同一位置），得到文件夹 `googlebook-nabu-v<版本>`。
3. 用 **Google Chrome** 或 **Microsoft Edge** 打开其中的 **`installer.html`**，按步骤操作：校验文件、通过 USB
   刷机并显示完整日志。**全新安装** 会清除所有数据，**更新** 会保留数据。

要求：Bootloader 已解锁，电量高于 50%，一根 USB 数据线。已经在使用 Googlebook OS？直接在平板上更新：
**Device helper > 系统更新**。

致谢：大部分硬件驱动来自社区（sm8150-mainline、postmarketOS、atria0、CFM880、Harshit Jain 等），详见 [Credits](#credits)。
