## Googlebook OS on Xiaomi Pad 5 — v0.1.0 "First light" 🎉

The first public release of the port of **Googlebook OS** (Google's Android 17 desktop OS) to the
**Xiaomi Pad 5 (nabu)**: Google's signed GKI 6.12 kernel, open-source drivers, full desktop UI with GPU
acceleration.

### 📥 How to install
1. Download **both** `googlebook-nabu-v0.1.0-part1.zip` and `googlebook-nabu-v0.1.0-part2.zip` (≈3.7 GB;
   GitHub allows max 2 GB per file).
2. **Extract both into the same place**: you get one folder `googlebook-nabu-v0.1.0` with all the files.
3. Open **`installer.html`** from that folder with Google Chrome or Microsoft Edge.
4. Follow the steps: choose the `googlebook-nabu-v0.1.0` folder (files are verified with SHA-256), put the
   tablet in FASTBOOT (Volume Down + Power), connect it and press **Install**. The full log is shown live.

Requirements: **unlocked bootloader**, battery above 50%. A clean install **erases all data**; choose
*Update* to keep it when the tablet already runs this port.

### ✨ Highlights
- **Desktop UI at 1600×2560 @ 120 Hz**, landscape by default, fluid thanks to **Turnip** (Mesa Vulkan 1.3 on
  the Adreno 640) — SurfaceFlinger and apps run on the GPU through ANGLE.
- **Touch and Xiaomi Smart Pen**: pressure (4096 levels), tilt, side buttons, correct coordinates.
- **Pen dock + wireless pen charging** (IDT P9418) with notifications: *Pen attached · Charging 45%*.
- **Wi-Fi** (WCN3990 / ath10k) out of the box.
- **Speakers** working (direct mode, conservative volume).
- **Safe battery charging** with a real fuel gauge: SMB5 charger driver with the correct PM8150B register
  scaling, float voltage capped at **4.40 V**.
- **Device helper** system app: pen status notifications, **Rotate** and **Flashlight** quick-settings tiles,
  remembered rotation, default **Spark** wallpaper (light/dark).
- **Custom boot animation** in the original Googlebook style and **Xiaomi Pad 5** in *Settings › About*.
- **New web installer** (`installer.html`): step by step, English / Italiano / 中文, live installation log,
  clean install or update keeping your data. Runs in Chrome/Edge over WebUSB — no tools to install.

### 🔧 Under the hood
- 42 kernel patches on ACK android16-6.12: nabu panel/touch/charger/sound drivers, **dual-DSI active-CTL
  backport** from 6.14 (fixes the half-blue screen), SMB5 charger (Casey Connolly's series + fixes),
  qcom_fg fuel gauge, pen dock + P9418, SLIMbus QMI retries, pd-mapper domains, I2C FIFO mode for the
  CS35L41 amplifiers, PM8150L flash LED.
- Laptop-specific components replaced by generic ones: KeyMint/Gatekeeper, minigbm allocator, drm_hwcomposer,
  health HAL, Bluetooth HAL bridged to the kernel `hci0`, rmtfs/tqftpserv for Wi-Fi.
- Faster boot: Googlebook's blocking `system_dlkm` module loading moved to the background.

### 🚧 Known issues
- No automatic rotation yet (the sensor DSP boots; the sensor client is in progress) — use the **Rotate** tile.
- No cameras, microphone or headset audio.
- Speaker protection DSP disabled: keep the volume moderate.
- Pen charging works only with the USB cable disconnected.
- Battery percentage may be inaccurate until a full charge cycle.
- Debug build: adb is open, data is not encrypted.

### 🙏 Credits
sm8150-mainline and linux-xiaomi-nabu contributors (map220v and others), Casey Connolly (SMB5 charger),
the Mesa/Turnip, postmarketOS and Linux communities, Android Cuttlefish. Port by **Giovix64**, built with
the help of an AI assistant.
