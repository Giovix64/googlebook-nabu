#GooglebookOS #Android17 #Port #NABU #Stable #Update

Googlebook OS for Nabu - v1.5 (Stable)
Android 17 Desktop
Based on Googlebook OS (Dell XPS Googlebook "mica")

▪️Download
▪️Alternative Download
▪️Installation Guide
▪️GitHub
▪️Donate: [PayPal](https://www.paypal.com/pools/c/9uOfkTmWiy) 💝

Notes:

- Based on the Googlebook OS December update (CL3B.260622.301.R2), with the December 2026 security patches
- GKI 6.12 + mainline drivers, custom-built kernel
- Googlebook OS is proprietary Google software: no prebuilt images, you build them with the provided scripts
- Easy install: open installer.html in Chrome/Edge (English / Italiano / 中文, live installation log)
- Clean install erases all data on the tablet; "Update" mode keeps your data
- Already on 1.0.x? Update right from the tablet: Device helper > System update (small incremental update from 1.0.16 and from the 1.0.15–1.0.19 test builds)
- Dual boot: after updating, back up the boot image again in WOA Helper

Changes since 1.0.7 (Expandable⏬):

- 📺 NEW: Screen cast (Miracast). Show the tablet on a TV or Miracast adapter: open Screen cast (or its Quick Settings tile), turn on Screen Mirroring on the TV and tap it. HD picture, sound on the TV
- 🔊 Speakers: no more crackling or distortion at high volume (bigger audio buffer, Xiaomi amplifier gains and speaker protection tuning for each of the 4 speakers)
- 🔋 Fixed the tablet turning off or restarting by itself while asleep; deep sleep back on by default for much better battery life with the screen off
- ⚡ Faster charging: up to ~16 W into the battery with USB-C PD 9 V chargers (about 3x faster than 1.0.7), with a battery temperature guard, and up to 2.2 A with USB-A wall chargers
- 🎙️ Microphone: fixed the sound system sometimes starting minutes late and leaving the mics off until a restart
- 🎧 Bluetooth: devices stay connected with the screen off (music keeps playing, keyboards/mice/pen wake the tablet); Bluetooth audio works
- 📡 Wi-Fi Direct works (nearby devices, phone apps on the tablet) and no longer drops your home Wi-Fi; Wi-Fi channel info read correctly
- 🕒 Date and time right as soon as the tablet turns on, even offline; no more instant wake-ups from an old clock alarm
- 💻 Terminal: tabs, key bar (Esc, Tab, Ctrl, arrows, Ctrl+C…), copy & paste, keyboard shortcuts
- 🐧 Linux: one-tap Reinstall with live progress and log, fixed installs stuck at 80%, downloads retry on connection drops, Linux apps open even while an update downloads
- 🌐 Play Store updates work behind a VPN
- 🔐 Optional root with KernelSU Next (Settings for tablet > System, off by default), kept after updates
- 🎬 Fixed Instagram and other apps closing on Full HD videos; fixed Night Light flicker; accurate battery percentage (real 8720 mAh profile)
- 🔄 System updates: incremental updates stay small after a dropped connection or with root on; welcome screen no longer comes back at every restart
- Device helper updated from 2.6.4 to 2.6.13

Current Issues:

- Cameras are not available a few seconds after startup
- Rarely, Bluetooth doesn't turn on after startup: restart the tablet
- Screen cast: apps that block screen sharing (like Netflix) show a black picture; if the TV doesn't show up, turn Screen Mirroring off and on again on the TV
- Wired headset not tested yet
- Debug build: adb open, data not encrypted
⚠️ Please report if found any

Credits:❤️

• Google (Googlebook OS, GKI kernel, Android Cuttlefish)
• Mesa / Turnip developers
• sm8150-mainline & linux-xiaomi-nabu community (map220v and others)
• Harshit Jain (nabu kernel fixes: amplifier gains, clock alarm, Wi-Fi)
• Casey Connolly (SMB5 charger driver)
• Debian and Flathub projects
• PostmarketOS & Linux mainline communities
• All testers

By @gio210707
Follow: @MiPad_5 / @NabuPortsHub
Join: @XiaomiPad5Global / @NabuPortsHubChat
