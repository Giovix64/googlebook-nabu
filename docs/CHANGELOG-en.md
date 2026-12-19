## 1.5.3NT
- Fixed the echo, doubled sound and ticking in video apps (like TikTok and Instagram). Android was told the wrong playback position (in jumps of 85 ms, without the audio buffer), so apps kept correcting the audio and video sync; now the position comes from the sound card and is accurate to a few milliseconds
- Fixed short gaps in the sound when the system was busy: the audio service threw away 85 ms of sound to catch up, now it plays it
## 1.5.2
- The pen reconnecting really no longer turns the screen on (1.5.1 still did): connecting a Bluetooth pen, keyboard or mouse no longer wakes the tablet. They stay connected while the screen is off, as before
- Fixed a rare restart while the tablet was going to sleep
- Device helper 2.6.15
## 1.5.1
- Fixed the battery running out and the tablet getting warm in a bag or case when the pen is nearby: the pen reconnecting no longer turns the screen on
- Speakers: protection against battery voltage drops, like Xiaomi's. At maximum volume the tablet no longer turns off by itself, and with a low battery the sound gets a little quieter on loud bass instead of distorting
- Linux: the download now resumes after a dropped connection instead of failing
- Linux: new "Install from a file" in Terminal, to install Linux without internet (Linux offline file, on GitHub and in the download folder)
- Device helper 2.6.14
## 1.5
- New: Screen cast (Miracast). Show your tablet on a TV or a Miracast adapter: open Screen cast (or its tile in Quick Settings), turn on Screen Mirroring on the TV and tap it in the list. The picture is sent in HD (720p) and the sound plays on the TV instead of the tablet
- Wi-Fi Direct no longer drops your home Wi-Fi when it connects to another device: it now uses its own connection
- This stable release also brings everything from 1.0.17, 1.0.18 and 1.0.19 (details below): no more speaker crackling or distortion, no more turning off by itself while asleep, faster charging at 9 V, Terminal tabs with copy and paste, and the right date and time right after turning on
- Device helper 2.6.13
## 1.0.19
- Speakers: no more crackling. Short, high-pitched sounds (like the charging sound) made the sound card stop and restart many times a second; now the audio buffer is big enough and playback is clean
- Speakers: no more distortion at high volume. The amplifiers now use Xiaomi's gain settings and the maximum volume is set just below the point where the sound started to clip
- Fixed: the tablet could turn off or restart by itself, especially with the screen off. The audio chip could flood the system with interrupts while going to sleep, and the sensor processor kept crashing when the tablet went to sleep in the middle of its startup
- The tablet no longer wakes up right away after going to sleep because of an old alarm left by the clock
- Wi-Fi: the information about nearby channels is now read correctly during every scan (before, it was mixed up)
- Device helper 2.6.12
## 1.0.18
- Faster charging with USB-C PD chargers at 9 V: up to about 16 W into the battery instead of 11 W with a 27 W (9 V / 3 A) charger, never drawing more than the charger offers
- Fixed: on some startups the sound system was slow to start (about 3 minutes) and then the microphones stayed off until the next restart. Now the audio processor starts first and is restarted right away if it gets stuck
## 1.0.17
- Terminal: tabs (tap + for a new one), a key bar with Esc, Tab, Ctrl, arrows and quick Ctrl+C / Ctrl+D / Ctrl+L / Ctrl+Z, and text selection with Copy and Paste. With a keyboard: Ctrl+Shift+T / W for tabs, Ctrl+Tab to switch, Ctrl+Shift+C / V to copy and paste
- Fixed: each time the Terminal was reopened, the old Linux shell kept running in the background
- Speakers sound better: each of the 4 speakers now uses its own speaker protection tuning from Xiaomi (before, all four used the bottom-right one)
- Date and time are right as soon as the tablet turns on, even offline or with automatic time off: the tablet's clock now works (before, after every restart the date went back to the day the system was built until it got the time from the internet)
- Device helper 2.6.11
## 1.0.16
- Fixed: Instagram (and other apps that show videos the same way) closed by itself when playing some videos, like Full HD reels and stories
- Better battery life with the screen off: the system's background helpers check much less often while the screen is off, and the kernel log no longer writes to storage every few seconds
- Deep sleep is back on by default: Light standby (Settings for tablet > Power mode) is now off, so the tablet really sleeps with the screen off. If your tablet restarts by itself with the screen off, turn Light standby back on
- Device helper 2.6.10
## 1.0.15
- Wi-Fi Direct works: it's needed by nearby devices and by features like using your phone's apps on the tablet (turn on Cross-device services in Settings on both devices)
- Faster charging with USB-A wall chargers: up to 2.2 A instead of 1.5 A at 5 V (the tablet lowers it by itself if the charger can't keep up)
- Device helper 2.6.9
## 1.0.14
- System updates: if the connection drops during a small (incremental) update, the next try stays small instead of downloading the full 2.9 GB package
- With root turned on, system updates stay small (incremental) instead of always falling back to the full package
- Fixed: the welcome screen after an update came back at every restart if it was closed before the end
- Device helper 2.6.8
## 1.0.13
- Battery level is now accurate: the battery's own profile (8720 mAh) is loaded into the fuel gauge, so the percentage no longer climbs too fast while charging or reads high at the end
- Fixed: Night Light (and other color filters like color correction and inversion) made the screen flicker between normal and filtered colors
- Optional root with KernelSU Next in Settings for tablet > System (off by default; it can break banking apps and Wallet), kept after system updates
- Device info shows the processor (Snapdragon SM8150) instead of "unknown"
- Device helper 2.6.6
## 1.0.12
- Linux apps now open (and settings apply) while a system update is downloading
- Play Store updates behind a VPN: the fix from 1.0.9 now really turns on by itself
- Charging at 9 V keeps full speed up to 45 °C (was 40 °C) and slows down further above 50 °C
## 1.0.11
- Charging: much faster and steadier with USB-C PD chargers that offer 9 V (most phone and laptop chargers, e.g. Samsung 25/45/65 W): about 3 A into the battery instead of 1-1.5 A, with a battery temperature guard
- Fixed: with 9 V chargers the fast-charge chip ran unregulated, which could make charging slow or stop and start
## 1.0.10
- Installing Linux retries downloads when the connection drops for a moment, instead of failing
- Fixed: tapping Reinstall (or Remove) twice in Settings for tablet > Linux could start two operations at once
## 1.0.9
- Settings for tablet > Linux: Reinstall Linux from scratch in one tap, and follow installing, reinstalling and removing with a live progress bar and log
- Fixed: installing Linux could stop at 80% ("Installing the system and graphics") and never finish
- Play Store updates now work behind a VPN: Google services running in the background also use the VPN (useful where Google is blocked)
## 1.0.8
- Bluetooth devices stay connected when the screen turns off: music on Bluetooth headphones and speakers keeps playing, and keyboards, mice and the pen can wake the tablet
## 1.0.7
- Based on the Googlebook OS December update (CL3B.260622.301.R2), with the December 2026 security patches
- From Google: network shares (SMB) and pinned folders in Files, Caps Lock back on the keyboard, numbered virtual desks with a switcher in the taskbar, and many fixes
- Device helper 2.6.4
## 1.0.6
- Linux apps use the graphics processor again (games like SuperTuxKart run smoothly)
- Real multitouch in Linux apps: games show their touch controls, and apps get touch gestures, Firefox included (Linux windows app 1.1)
- Removed Google's stock Terminal app (it can't run on this tablet): use the Linux Terminal
- Removed Termux:X11: Linux apps open in their own windows, it was no longer used
- Linux: FUSE works, so you can mount network folders (for example with sshfs) and run AppImages
- Linux downloads (Firefox, Files…) go to the Download folder you see in Android, and the other way round
- Linux: .deb packages open in GNOME Software, to install them with a tap
- Device helper 2.6.3
## 1.0.1
- Linux app store (GNOME Software with Flathub): if you skipped it in the setup, the welcome back screen offers it, and you can install it any time from Settings for tablet > Linux
- Fixed: a big empty box in Settings for tablet > Linux after tapping Install
- Device helper 2.6.2
## 0.99.9
- A new look for the setup, the welcome back screen, System update and Settings for tablet, in the Googlebook OS style: big expressive type, shapes that move and morph, grouped settings and new switches
- Pen buttons: choose what each button does with a press and a long press: Magic Pointer, Circle to Search, Gemini, screenshot, quick note, back, or leave it to the app (Settings for tablet > Pen)
- A short video shows what your tablet can do at the end of the setup and on this screen
- If you choose Linux in the setup, it starts installing while the video plays
- Quick Settings: auto-rotate and flashlight are there by default, and auto-rotate is the one that works on this tablet
- The battery percentage is the real one (it showed 100% too early)
- Linux games and apps that draw with the processor (for example SuperTuxKart) no longer show a black window
- Device helper 2.6.0
## 0.99
- Linux apps open in their own windows, like Android apps: several at once, each with its own name and icon in the title bar and taskbar, and you can move, resize and close them
- Flathub: install Linux apps from Flathub in GNOME Software, the new app store (in place of Synaptic). Flatpak apps run in their sandbox and appear in your app list like the others. This needed a new kernel (with user namespaces), built with all the tablet's drivers
- Linux apps follow Android's dark theme
- Touch in Linux apps: swipe to scroll, long press for right click, long press and drag to select or move
- A keyboard button in every Linux app window opens the on-screen keyboard; Back works as Esc
- Linux app names and icons in the app list always match
- Cameras: the preview is upright, no longer turned sideways
- Better battery life: fewer background wake-ups (system services meant for Chromebooks, log spam, frequent checks)
- Device helper 2.5.4
## 0.5
- Linux audio playback goes through Android's media mixer. Existing Debian installations need `pulseaudio` and `libasound2-plugins`; restart Debian after installing them. Microphone capture is not included.
- Linux starts D-Bus services when available. Discover's launch log is at `$XDG_RUNTIME_DIR/discover.log`. Synaptic remains available for package installation.
- If Termux:X11 shows “Not connected” on a clean install, install the matching upstream APK as an update for the desktop Android user.
- Device helper 2.5.2
## 0.4.39
- Set up Linux right from the first setup or the welcome screen after an update, together with an app store (Synaptic) to install Linux apps. They appear in your app list
- Follow the Linux installation live: a progress bar in the Terminal app and a progress notification you can watch from any app
- Linux apps: more of them start (for example OpenBoard), they always resize with their window, and installing works on networks that block public DNS servers (such as many universities)
- The window for Linux apps (Termux:X11, open source) is now built in: nothing else to install
- Device helper 2.5.1
## 0.4.38
- New Terminal app: a full Debian Linux (13, trixie) next to Android, with apt, sudo, developer tools and your Download folder in /mnt/shared. Set it up from the Terminal icon or from Settings for tablet. It runs directly on the tablet (Googlebook's own Linux terminal needs virtualization, which the Pad 5 doesn't have)
- Linux apps with a window (for example a text editor) appear in the app list with their own name and icon, like Android apps. Apps you install with apt show up there by themselves. They fill their window and follow its size, use the GPU, react to touch directly, and a keyboard button over them opens the Android keyboard.
- Device helper 2.5.0
## 0.4.37
- The built-in microphones work: voice recordings, calls and voice messages. If the sound system was slow to start, Settings for tablet > Microphone tells you to restart the tablet to turn the microphone on
- Sound: the fix for the speakers and SoundWire during sleep is back (it was not the cause of the restarts)
- Tablets upgraded to UFS 4.0 storage: the storage now uses the mode these parts need (they stopped on the boot logo). Not yet tested on an upgraded tablet: please report
- Device helper 2.4.4
## 0.4.36
- Fixed: switching between the front and rear camera could restart the tablet or leave the camera frozen until a restart
- Rear camera: autofocus. It focuses by itself when the camera opens and again when you point it at something else
- Better photos: less noise in low light, more contrast, natural colours (no more purple tint)
- Device helper 2.4.3
## 0.4.35
- Fixed: the tablet could restart by itself (or the screen stay black) when turning the screen on or off. The cause was found: the display's power supply could be left switched off while the screen was off
- New Light standby, on by default (Settings for tablet > Power mode): with the screen off the tablet rests without going into deep sleep, which could also make it restart. It uses a little more battery
- Speakers work again (they were silent in 0.4.22) and sound is ready about 20 seconds after startup. Videos play at the right speed again
- Cameras: the front and rear cameras work in the Camera app. Switch between them with the button next to the shutter. Colours are natural, and the camera hardware is switched on only while an app is using it
- After startup the cameras need a few seconds: a "Camera starting" notification tells you when they are ready. The preview is still turned sideways: this will be fixed in a future update
- New setup for Googlebook OS, in place of Google's (no more forced Google update step): language, Wi-Fi, Google Account, screen lock, display size and refresh rate, power mode, auto-rotate, auto-brightness, cover lock, Linux and updates. It is translated into English, Italian, Spanish, French, German and Portuguese and can switch the language of the whole system
- New "Welcome back" screen after every update: it shows what's new and lets you review the tablet settings
- New update channels: Stable, Experimental (versions ending in E) and Not tested (versions ending in NT). Choose yours in Device helper > System update > Update channel. Before installing, the update screen lists the known problems of that version and what it fixes. Updates install as small incremental packages, also when you switch channel, and you can go back to a more stable channel
- Updates now work also with Windows or Linux installed next to Android ("Could not select the new slot" fixed). After updating, set up your dual boot tool again (WOA Helper: back up the boot image again; Dualboot Kernel Patcher: patch the new boot image)
- Fixed: the tablet could get stuck on a black screen while starting, especially right after an update
- If an update can't switch to the new system, the Device helper now tells you why
- Updated graphics driver: apps and the camera can use video frames directly on the graphics processor
- A kernel log of every startup is kept on the tablet, to understand any restart
- Device helper 2.4.2
## 0.4.17
- Faster startup: the startup animation appears about 15 seconds earlier
- Fixed: the screen turned back on by itself after pressing the power button
- Sound is available sooner after startup, and no longer stays missing until a restart
- EXPERIMENTAL TEST - Auto-brightness: turn it on in Settings for tablet or in Quick Settings
## 0.4.16
- EXPERIMENTAL TEST - Auto-rotate screen: turn it on in Settings for tablet (uses the tablet's accelerometer)
## 0.4.14
- Smoother animations in Balanced mode (the app you're using gets a speed boost)
- New Screen refresh rate option in Settings for tablet: 120 Hz or 60 Hz
- EXPERIMENTAL TEST - automatic rotation, step 1: the sensor processor now stays on (screen rotation does not change yet)
## 0.4.13
- The startup animation is no longer upside down
- Much better battery life: the processor no longer runs at full speed all the time
- New Power mode in Settings for tablet: Performance, Balanced or Battery saver
- The Device helper app now really updates with the system (it was stuck on an old version)
## 0.4.12
- Brightness slider works across its whole range (before, only the last third really changed the screen)
## 0.4.11
- Updates no longer get stuck: if the Wi-Fi drops, the download resumes where it stopped
- Smaller updates more often (only the changes), also when you skipped a version
## 0.4.10
- Wi-Fi no longer drops on routers with band steering
## 0.4.9
- Fixed: the screen crashed with some video apps (YouTube Music)
## 0.4.6
- Fixed: the screen crashed with some video apps (YouTube Music)
- The updater shows an error instead of getting stuck when the download can't start
## 0.4.5
- All 4 speakers really play now, in stereo
## 0.4.4
- All 4 speakers play, in stereo
- The updater no longer gets stuck on "downloading" after installing a build from a PC
## 0.4.3
- Display size slider in Settings for tablet now works
- "Lock when the cover is closed" works: turn it off and the screen stays on with the cover closed
## 0.4.2
- Speaker protection with your tablet's factory calibration: cleaner sound at high volume
## 0.4.1
- Louder speakers
- Sound works in all apps (YouTube, music...) right after startup
## 0.4.0
- Speakers fixed: clean sound, no more buzzing
- Better security: USB debugging asks for permission again, no more debug access over the network
## 0.3.1
- Bluetooth stays connected with the screen off: music and calls keep playing on your headphones
- New "Settings for tablet" page in Settings: display size slider and "lock when the cover is closed"
- Settings > System > System update now opens the Googlebook OS updater
- Build number shows the Googlebook OS version
- This welcome screen after every update
## 0.2.11
- Much faster Wi-Fi (over 100 Mbit/s on WPA2/WPA3 routers)
## 0.2.10
- On mixed WPA3/WPA2 networks the tablet uses WPA2
## 0.2.7
- 5 GHz Wi-Fi works on all routers, including single-name 2.4/5 GHz networks
## 0.2.4
- Bluetooth works
## 0.2.2
- November 2026 kernel
## 0.2.0
- Android security update: November 2026
## 0.1.3
- Install updates directly from the tablet
