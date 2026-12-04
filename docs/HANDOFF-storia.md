# Storico dettagliato — Googlebook OS su Xiaomi Pad 5 (nabu), fino al 01/12/2026

> Diario tecnico completo delle sessioni precedenti. Il punto di partenza è `docs/HANDOFF.md`.

Riepilogo per riprendere il lavoro in una nuova sessione. Rispondere in italiano. L'utente esegue lui i flash
(fastboot) e `publish.sh` (passphrase SSH via ssh-agent in fish). Mai scrivere password/PIN per l'utente.

## Stato (29 nov 2026)
- Pubblicate via OTA: 0.4.9 e **0.4.10** (Wi-Fi band steering, molti utenti ce l'hanno).
- **0.4.11** = fix OTA (gbos-ota segue il log di update_engine, riprende i download, cmd con timeout; app 2.2.0 con
  `inc_failed_for` per versione, attesa 60 s, `incrementals` multipli). Da pubblicare con
  `FROM="release/googlebook-nabu-v0.4.10 release/googlebook-nabu-v0.4.9 release/googlebook-nabu-v0.4.5"`
  (la PRIMA è l'unico incrementale che leggono le app vecchie ≤ 0.4.10: metterci l'ultima pubblicata).
- **0.4.12** = curva luminosità (patch kernel 0046, `work/brightness-fix/ktz8866.ko` via VB_DROP), da pubblicare
  SENZA FROM (solo completo) per provare un download pesante con l'updater nuovo.
- **0.4.13** pubblicata (batteria: schedutil + Power mode, cdsprpcd tolto, impronta system_ext con la versione ->
  l'app si aggiorna davvero, boot animation a 90). **0.4.14** SPERIMENTALE pronta: gbos-sensors + hexagonrpcd (SLPI
  acceso, nessun HAL), Balanced con top-app uclamp.min 20 (Gio: 120 Hz di nuovo fluidi), scelta 120/60 Hz.
  Dopo l'installazione: `getprop debug.gbos.sensors`, `/data/vendor/gbos/hexagonrpcd.log`, `qrtr-lookup` (servizio 400).
- **Fluidità 120 Hz** (misurato 29/11): pannello davvero a 120 Hz, ma SurfaceFlinger compone TUTTI i livelli con la
  GPU (CLIENT, usesDeviceComposition=false; "GPU missed frame count" in migliaia), probabilmente per la rotazione di
  90° (pannello verticale, desktop orizzontale: il DPU SM8150 mainline non ruota i piani). Tablet settings: 60 Hz
  0,4% jank, 120 Hz 9-33%; Impostazioni 28-32 ms mediani. Ricompilare le app (bg-dexopt) non cambia niente.
  Decisione di Gio: resta 120 Hz predefinito. Da indagare: rotazione nel DRM/pannello, RenderEngine skiavk.
- **Sensori (30/11)**: FUNZIONA il DSP. Servivano insieme patch 0047 (fastrpc: buffer del sensors PD dal remote heap)
  e 0048 (DTB: fastrpc_mem 16 MB + memory-region e qcom,vmids HLOS/MSS_MSA/SSC_Q6/ADSP_Q6 sul nodo sdsp, come sdm845).
  La 0.4.15 (solo 0047) andava in bootloop (XPU reset a ~30 s): payload tolto dal server, 0.4.14 ripubblicata.
  Con 0047+0048 (vendor_boot provato a mano, slot b): SLPI running, `qrtr-lookup` mostra il servizio 400 "Snapdragon
  Sensor Core" sul nodo 9. hexagonrpcd: il DSP vorrebbe scrivere `sns_reg_version` (sola lettura, innocuo per ora).
  **0.4.16** = 0.4.14 + 0047 + 0048 (vendor_boot identico byte per byte a quello provato; patch_release ora ha VB_DTB).
  **ROTAZIONE AUTOMATICA FATTA (0.4.16, provata da Gio in tutte e 4 le posizioni)**: `scripts/sensors/gbos-ssc.c`
  (client SSC statico: QRTR+QMI 0x20/0x21/0x22 + protobuf a mano, formati da libssc in work/src/libssc), servizio
  `gbos_ssc` (`gbos-ssc rotate`): con files/ota/autorotate=1 legge "accel" a 5 Hz (no wakeup) e imposta
  user_rotation (accelerometer_rotation=0); mappa assi "0321" (gravità +x = rotazione 1). Interruttore in Settings
  for tablet + tile "Auto-rotate". Prova: `gbos-ssc test [accel|ambient_light] n`.
  PROSSIMO (domani): luminosità automatica con "ambient_light" (BU27030, letto ok: ~2,1 lux, report "on change"
  con msg 514): curva lux->luminosità come mBrightnessLevelsLuxMap, media nel tempo, solo a schermo acceso;
  interruttore + tile. Poi: speaker, barra di navigazione, composizione GPU (rotazione nel DRM).
- **Avvio lento (30/11)**: boot animation a ~33 s per due `wait` bloccanti: init.target.rc:40 (UFS, percorso soc/
  invece di soc@0, 5 s) e system gscutil.rc:16 (`wait /dev/tpm0 10`, niente TPM, 10 s). **0.4.17 COSTRUITA (30/11)** (hook `scripts/release/hooks/v0.4.17.sh` provato a secco, changelog e app 2.2.6 già aggiornati):
  `PARTS="system vendor system_ext product" scripts/release/patch_release.sh release/googlebook-nabu-v0.4.16
  googlebook-nabu-v0.4.17 scripts/release/hooks/v0.4.17.sh` (prima `bash apps/penstatus/build.sh`). Prima volta
  che si modifica la partizione system. Atteso: boot animation a ~18 s.
  La 0.4.17 contiene anche: `bluetooth.power.suspend.hid_wake_up.enabled=false` (lo schermo si riaccendeva da solo:
  PhoneWindowManager.wakeUpFromBluetooth quando la penna si ricollega), gbos-ssc "service" con luminosità
  automatica (ambient_light, curva lux di mica interpolata in log, media ~2 s, solo a schermo acceso,
  `cmd display set-brightness`), interruttore + tile Auto-brightness (FlagTile), schermata aggiornamenti senza
  getprop ogni secondo. Da fare: double tap to lock (prossime versioni), barra di navigazione, speaker.
- NON sostituire a caldo ktz8866.ko (rmmod/insmod): il tablet si riavvia.
- Release in `release/googlebook-nabu-vX.Y.Z/`, OTA in `work/ota/<ver>/` (+ `from-<ver>/`).
- Chiavi solo in `~/.config/googlebook-nabu/` (update_key.pem, ota_key.pem, apk.keystore, storagebox*.conf): mai nel repo.

## Come si fa una release
1. Modifiche in `scripts/...` / `apps/...`; changelog utente in `docs/CHANGELOG-en.md` (sezioni `## x.y.z`, finisce nella
   schermata di benvenuto dell'app). Per ogni release: alzare `versionCode`/`versionName` in
   `apps/penstatus/AndroidManifest.xml` e `bash apps/penstatus/build.sh`.
2. Hook `scripts/release/hooks/vX.Y.Z.sh` (copiare l'ultimo: aggiorna `ro.vendor.gbos.version`, display id in system_ext
   e product, installa file).
3. `PARTS="vendor system_ext product" [VB_DROP="+lib/modules/x.ko=file"] bash scripts/release/patch_release.sh release/<base> googlebook-nabu-vX.Y.Z scripts/release/hooks/vX.Y.Z.sh`
4. Pubblicare (genera da solo OTA completo + incrementale): `FROM=release/<ultima pubblicata> scripts/update/publish.sh release/googlebook-nabu-vX.Y.Z X.Y.Z "note"`.
   Un solo incrementale per `latest.json`. NON lanciare publish mentre gira un altro make_ota (cartella tmp condivisa).

## Accesso al tablet
- adb USB con autorizzazione; chiave del PC in `/product/etc/security/adb_keys` (dalla 0.4.4).
- Shell di root solo su richiesta: `adb shell setprop debug.gbos.rootshell 1`, `adb forward tcp:2323 tcp:2323`,
  `TSH_HOST=127.0.0.1 TSH_PORT=2323 python3 -I scripts/nabu/tsh.py '<cmd>' <timeout>`; comandi lunghi: script in
  `/data/local/tmp` e `> file`. Spegnere dopo: `setprop debug.gbos.rootshell 0`. adb forward si perde ai riavvii UI.
- Utente Android desktop = user 10 (`/data/media/10/...`).

## Risolto oggi
- **Speaker**: `patches/kernel/0043` (cs35l41 slot TDM 32 bit = params_physical_width) e `0045` (sm8150: DSP_A su tutti
  gli ampli, sinistra slot 6, destra slot 2; AFE mask 0x44 invariata). Moduli in `work/audio-fix/`, in vendor_boot via VB_DROP.
  `scripts/audio/gbos-audio-route.sh`: DSP di protezione Cirrus + calibrazione da `/mnt/vendor/persist/audio/cs35l41_cal_*.txt`
  (ripiego modalità diretta), volume 817/analog 10, riavvio HAL+audioserver quando arriva la scheda.
- **Sicurezza**: niente adb via rete, `ro.adb.secure=1`, root shell spenta di default.
- **DPI**: gbos-ota usa `/system/bin/cmd window density` (wm nel servizio non trovava cmd).
- **Cover**: Googlebook `DesktopDeviceStateProvider` → stato CLOSED = dorme. gbos-ota forza `cmd device_state state 2`
  quando `lid_behavior=0`; overlay `apps/fwoverlay` (config_lidControlsSleep=false) in /product/overlay.
- **Updater**: all'avvio annulla aggiornamenti interrotti; errore se nessun byte in 60 s.
- **Crash YouTube Music (SurfaceFlinger, buffer YV12)**: `patches/mesa/0002` — Turnip legge piani/stride dal handle minigbm
  (magic 0xABCDDCBA; strides a magic-21, offsets a magic-17; piani = stride non nulli; YV12→DRM YVU420). Build:
  `scripts/gpu/build_turnip.sh` (NDK r27c in work/toolchain, mesa in work/src/mesa al commit di `patches/mesa/BASE.txt`).
  Non provare driver con bind mount da /data: il linker lo rifiuta.
- Kernel/moduli: `scripts/kernel/build_modules.sh` (ACK 08dd7534 + patches/kernel, Clang r536225, `work/toolchain/hostbin/bc`
  è uno shim Python). Ricompilare solo moduli: `make O=work/kernel-build ... modules`.

## Aperto / da fare
1. **0.4.10 (test)**: servizio `scripts/wifi/gbos-wifi-btm.sh` (wpa_cli set_network disable_btm 1) + regola CIL
   `hal_wifi_supplicant_default → vendor_qti_init_shell unix_dgram_socket sendto` + regione IT anche per l'Italia.
   Causa: router WINDTRE con band steering manda "Disassociation Imminent" (802.11v) ogni minuto → riconnessione allo
   stesso AP 5 GHz (ch 52 DFS) → handshake/traffico bloccati. Da provare; se ok togliere "TEST:" dal changelog.
2. **Utente spagnolo**: reti separate, 5 GHz sempre "Error de configuración de IP" (DHCP fallisce), 2.4 ok. In attesa di
   canale/larghezza/sicurezza della sua rete 5 GHz.
3. **Utente su 0.4.5**: l'app mostra "installa da PC" se gbos-ota non raccoglie la richiesta entro 15 s. Fix da fare:
   timeout sui `cmd` in gbos-ota e logica cover in background; nell'app attesa più lunga e messaggio "riavvia e riprova".
4. Wi-Fi a schermo spento per app scelte (Googlebook forza la disattivazione dei wakelock allo spegnimento): lista in
   Settings for tablet + esenzione.
5. Taratura speaker per singolo ampli (`BL/BR/TL/TR-cs35l41-dsp1-spk-prot.bin`): serve `dsp.system_name` su DT nel driver.
6. Audio disponibile solo ~3 min dopo l'avvio (scheda attende il codec WCD9340 via SLIMbus).
7. Bottoni della penna in Settings for tablet (servono eventi via getevent con la penna collegata in Bluetooth).
8. **Luminosità (utente spagnolo)**: quasi tutta la variazione è nell'ultimo terzo della barra. Misurato: catena
   lineare float→KTZ8866 (0.25→511, 0.5→1023, max 2047), ma la barra usa la curva gamma HLG di Android
   (barra 50% ≈ 8%, 67% ≈ 18%). Fix proposto: displayconfig con mappa nits/backlight più "percettiva" per il
   display fisico 0 (`/vendor/etc/displayconfig/display_id_0.xml` / `display_port_0.xml`; i file presenti sono di mica).
9. **Rotazione automatica** (indagine 29/11): SLPI parte (fw `qcom/sm8150/xiaomi/nabu/slpi.mbn`) ma dopo ~40 s
   "sensor_process USER-PD DOG detects stalled initialization" -> crash -> resta offline: nessuno serve FastRPC al
   sensorspd. Serve **hexagonrpcd** (linux-msm, FastRPC mainline; i demoni Qualcomm di mica usano l'ABI downstream)
   con `-d sdsp -s -R <root>`: `sensors/registry` -> `/mnt/vendor/persist/sensors/registry/registry` (registry Xiaomi
   completo: lsm6dso_0 con orient/placement/fac_cal, bu27030 luce, ak0991x magnetometro, adux1050 prossimità),
   `sensors/sns_reg.conf`, `sensors/config`. Lato Android: provare prima l'HAL di mica (multihal + `sensors.qsh.so`,
   già in esecuzione, oggi "No Sensors"), altrimenti HAL proprio con libssc. Boot animation: orientamento fisso
   (`ro.bootanim.set_orientation_0`, 90 dalla 0.4.13), non dipende dai sensori.
   **Luminosità automatica (tile)**: nessun sensore (`dumpsys sensorservice`: "No Sensors"),
   dipendono dal lavoro SSC/hexagonrpcd (roadmap §3). `screen_brightness_mode` è 1 anche senza sensore di luce.
10. **Barra di navigazione** (utente spagnolo, screenshot 29/11): con la navigazione a 3 pulsanti i tasti
    indietro/home/recenti finiscono sopra le icone della taskbar di Googlebook (il "indietro" copre l'icona di
    Impostazioni). Probabile: la taskbar desktop non riserva spazio ai pulsanti a destra (larghezza/densità del
    tablet, 2560 px a 250 dpi). Da fare nella prossima release insieme agli speaker.
    **Root con Magisk non riesce** (utente spagnolo): capire come prova (patch di boot o init_boot? GKI 6.12 con
    ramdisk in vendor_boot) e dove fallisce.
15. **Batteria** (misurato 29/11 sul tablet di Gio, 0.4.11): schermo acceso ~46%/h, spento ~3,2%/h.
    - CPU sempre in `performance`: il power HAL di mica chiede `walt` (`powertool set-governor walt`, assente nel
      nostro kernel). FIX 0.4.13: gbos-ota applica `files/ota/power_mode` (performance/normal/saver; normal =
      schedutil) ogni 5 s; selettore "Power mode" in Settings for tablet.
    - `vendor.cdsprpcd` si riavviava ogni 100 ms (~8000 righe/min, listener CDSP "Operation not permitted"). FIX
      0.4.13: rc tolto.
    - Schermo spento: la sospensione (s2idle) funziona (6,5 h con 3 min di uptime) ma 3,2%/h è tanto: cpuidle ha
      solo WFI + cpu-sleep-0-0, nessuno stato di cluster/SoC (domain idle states nel DT?). Da studiare.
    - Da rimisurare dopo la 0.4.13 (`dumpsys batterystats --charged`).
16. **OTA**: si bloccano spesso e scaricano molto lentamente (Storage Box; capire se è il server, il download
    nell'app o la ripresa dopo interruzione).
17. **Audio gracchia per circa il primo minuto** di video, poi si sistema da solo (DSP di protezione Cirrus /
    calibrazione che parte in ritardo? riavvio HAL quando arriva la scheda?).
11. **OTG utente spagnolo**: SanDisk exFAT 256 GB rilevata (USB 2.0), `fsck.exfat` parte ma il log finisce prima del mount.
12. **Wi-Fi 5 GHz utente spagnolo** (Movistar/MitraStar, ch 52): 4-way ok, DHCP senza risposta; sui 5 GHz AID 83-86.
    Ipotesi: firmware/risparmio energetico con AID alti. Prova possibile: AP dal PC (Intel, solo 2.4 GHz) con hostapd
    modificato per AID ≥ 80; `gbos-regdom ps off` per provare senza risparmio energetico.
13. **SELinux gbos-ota** (rimandato alla rimozione dei domini permissivi: regole CIL verso media_rw_data_file con
    categorie MLS = rischio di policy che non compila all'avvio; oggi il dominio è permissivo e funziona): accesso a `/data/media/10/.../com.gbos.devicehelper/files/ota` (categorie `c522,c768`)
    passa solo perché il dominio è permissivo: probabile causa del punto 3.
14. Avviso: crash ripetuti di SurfaceFlinger attivano il Rescue Party (riavvio verso recovery): far riprodurre i crash una volta sola.

## Fotocamere (30/11) — FUNZIONANO A LIVELLO KERNEL
- Fonte: github.com/CFM880/nabu-camera (base postmarketOS sm8150 6.14.11, commit 5181e13). Diff sulla base ->
  patches/kernel/0049 (CAMSS SM8150, CCI, camcc, ov13b10, ov8856, cn3927, sm8150-xiaomi-nabu-camera.dtsi incluso
  in nabu.dts, tolto l'override del model). Unica modifica per il GKI: camss-video usa video_device_pipeline_start
  (video_device_pipeline_alloc_start non è esportato, TRIM_UNUSED_KSYMS). Config: 6 moduli in nabu_gki.fragment,
  nessuna opzione built-in cambiata.
- Prova: work/camera/vendor_boot-camera-test.img (0.4.17 + DTB fotocamere) flashato su vendor_boot_b; moduli caricati
  a mano da /data/local/tmp/cam (camcc-sm8150, i2c-qcom-cci, ov13b10, ov8856, cn3927, qcom-camss): sensori trovati
  (ov13b10 4-0010 su CSIPHY0 4 lane, ov8856 5-0010 su CSIPHY1 2 lane, cn3927 4-000c), /dev/media0, video0-15.
- `scripts/camera/gbos-camtest.c` (pipeline RDI grezza) + `scripts/camera/raw2png.py`: anteriore 3280x2464,
  posteriore 4208x3120, SGRBG10 packed, ~30 fps, nessun errore CSID. Foto in work/camera/samples/ (scure: esposizione
  di default, nessun ISP).
- PROSSIMO: Android. Idea: demone gbos-camd (Bayer -> ISP software: AE con i controlli del sensore, AWB, demosaic,
  gamma -> YUYV) che scrive su un v4l2loopback, visto dall'HAL "external camera" (webcam USB) di Googlebook; oppure
  libcamera + suo HAL Android (più completo, molto più lungo).
- Microfono: catena trovata (AMIC1/ADC1 e AMIC3/ADC3 -> DEC0/DEC1 -> SLIM TX0/TX1 -> SLIMBUS_0_TX -> MultiMedia1,
  usare /vendor/bin/tinymix), ma Gio sente solo rumore con un'app: da finire, NON metterlo in release.
- **libcamera su Android (30/11)**: `scripts/camera/build_libcamera.sh` (v0.7.0 + 3 patch). Sul tablet
  (/data/local/tmp/lc, LD_LIBRARY_PATH + LIBCAMERA_IPA_MODULE_PATH/PROXY_PATH/CONFIG_PATH, tuning nabu-camera in
  config/simple/, LIBCAMERA_SOFTISP_MODE=cpu): `gbos-libcam list` vede 0: ov13b10 (posteriore), 1: ov8856
  (anteriore); cattura ABGR8888 1640x1232 con AE/AGC funzionanti (esposizione fino a 33 ms, guadagno fino a 16x).
  Provider Android: Googlebook ha solo android.hardware.camera.provider-usb-service.android-desktop (legge i
  descrittori USB: niente v4l2loopback). Piano: provider "external camera" AOSP (V4L2) + v4l2loopback alimentato da
  un demone libcamera.
- **Fotocamera nell'app (30/11, FUNZIONA l'anteriore in anteprima)**: webcam USB virtuale = dummy_hcd.ko +
  usb_f_uvcb.ko (fork di f_uvc con streaming bulk, work/src/uvcb) + gadget configfs (`scripts/camera/gbos-uvc-gadget.sh
  up front 0x5a01`, una sola volta per boot: ricrearlo richiede riavvio) + `scripts/camera/gbos-uvcd.cpp` (libcamera ->
  YUYV sul nodo video del gadget; NON è /dev/video0 se CAMSS è caricato prima: cercarlo per device "gadget").
  Fix trovati: (1) usb_ep_autoconfig rimette il bulk a 64 byte -> in HS dummy_hcd non abilita l'ep -> -EPROTO (-71):
  wMaxPacketSize 512/1024 forzato dopo l'autoconfig; (2) gbos-uvcd andava in crash al COMMIT ripetuto (segnale
  collegato due volte): camera acquisita una volta, COMMIT uguali ignorati; (3) autosospensione USB disattivata da
  thread (power/control=on, solo a probe finita); (4) mesa/turnip: u_gralloc fallback legge il fourcc NV12 dal
  cros_gralloc_handle di minigbm (formato 0x23 YCbCr_420_888) -> provider (StreamAdapter Vulkan) e app (ANGLE) ok.
  Turnip nuovo NON ancora nel vendor: test con bind mount (/data/local/tmp/cam/vk.sh). Script di prova sul tablet:
  /data/local/tmp/cam/boot.sh (moduli + gadget + uvcd + log) e vk.sh.
- **0.4.18 (SPERIMENTALE, compilata 30/11, NON provata né pubblicata)**: hook scripts/release/hooks/v0.4.18.sh
  (base release/googlebook-nabu-v0.4.17, VB_DTB=work/camera/sm8150-xiaomi-nabu.dtb, PARTS="vendor system_ext
  product"). Contiene: servizio gbos_camera (scripts/camera/gbos-camera.sh; moduli/libcamera in
  /vendor/lib64/gbos-camera, tuning in /vendor/etc/gbos-camera, /vendor/lib/modules è un link a vendor_dlkm),
  gbos-uvcd multi-camera (un processo, front=/rear=, stallo host 2 s = fine stream, una camera alla volta),
  internal_usb_camera_info.txtpb con 2717:5a01 front / 5a02 back, turnip NV12, camss con patches/kernel/0050
  (crop verticale CSID: risolto il reset del SoC con la posteriore), tuning senza CCM (magenta), display landscape
  nativo (ro.surface_flinger.primary_display_orientation=ORIENTATION_90: finestre desktop e anteprima camera giuste;
  bootanim senza set_orientation_0; GBOS_SSC_MAP 3210; gbos-ota converte user_rotation una volta), app 2.2.7
  (avviso "Camera starting" via debug.gbos.camera), gbos-ota con motivo del rifiuto di gbos-slot.
  Da provare: touch/penna e rotazione col display landscape, anteprima eventualmente capovolta di 180°, reset
  residui (finora: 3 reset; l'ultimo riprodotto con la posteriore e corretto), incrementali FROM 0.4.17 (verificare
  che release/0.4.17, 07:26, corrisponda alla 0.4.17 pubblicata alle 07:15).
- **0.4.18 RITIRATA** (schermo nero: avvio mai completato; boot animation verticale; servicemanager riavviato e
  system_server senza SurfaceFlingerAIDL a inizio avvio): il display landscape nativo NON va rimesso senza una prova
  a mano con ritorno sicuro. Anche gbos_camera andava in loop (class late_start, non oneshot).
- **0.4.19** (hook v0.4.19.sh, base 0.4.17 pubblicata): 0.4.18 senza display landscape; gbos_camera oneshot a
  sys.boot_completed=1, log /data/vendor/gbos-camera.log; fix gadget: niente "ln -sf" (il toybox vendor rinomina un
  link temporaneo, configfs dà EPERM). Fotocamere ok, anteprima ruotata di 90° (l'app compensa ROTATION_90 con
  sensor orientation 0). Provato e scartato: fotogrammi verticali con immagine ruotata in gbos-uvcd (opzione @90/@270,
  rimasta nel codice): l'app non apre fotocamere con sole risoluzioni verticali.
- release/googlebook-nabu-v0.4.17: super.img.002/.007 riportati a quelli pubblicati e manifest.json corretto
  (anche quello pubblicato sulla Storage Box aveva hash sbagliati per .002/.007: work/rollback17/manifest.json).
- **CAUSA DEI BLOCCHI ALL'AVVIO (30/11, trovata sulla 0.4.19 via OTA)**: gbos-audio-route.sh (dalla 0.4.17)
  riavviava l'ADSP a ogni avvio; con il codec WCD9340 già in accensione lo stop risveglia SoundWire
  (swrm_runtime_resume -> clk_prepare -> swclk_gate_enable -> scrittura SLIMbus) mentre SLIMbus è in SSR
  ("HW wakeup attempt during SSR"): la scrittura resta appesa col lock globale dei clock -> UFS/GPU/cpufreq in D,
  /data inaccessibile, boot mai completato. Diagnosi: /proc/<pid>/stack dei processi in stato D (shell di root).
  Tolto nella 0.4.20. Probabile spiegazione anche dei "reset improvvisi" (watchdog dopo il blocco) e forse della
  0.4.18 (il display landscape potrebbe essere innocente: da riprovare). Da fare: correggere anche nel kernel
  (slim-ngd che non aspetti all'infinito durante SSR).
- **0.4.20** (hook v0.4.20.sh, base 0.4.19 pubblicata): correzione audio sopra + app 2.3.0 con setup Googlebook OS
  (SetupActivity, 6 lingue, Bentornato dopo gli aggiornamenti al posto di WelcomeActivity) + via i setup di Google
  (SetupWizardPrebuilt, SetupWizardDesktopPrebuilt) + CHANGE_CONFIGURATION in privapp-permissions-gbos.xml e
  hidden-api-whitelisted-app in system_ext/etc/sysconfig/gbos.xml. Compilata, non provata.
- **0.4.20 RITIRATA** (latest.json di nuovo sulla 0.4.17): reset del SoC quando il tablet entra/esce dalla
  sospensione di sistema (non al semplice spegnimento dello schermo). Esclusi: moduli camera, webcam virtuali, DTB
  camera (anche con la vendor_boot 0.4.17 si resettava). Ipotesi principale: riavvii dell'ADSP fatti dallo script
  audio a metà accensione del codec (senza il riavvio all'avvio la scheda mancava e partivano quelli di riserva)
  che lasciano SLIMbus a metà; altri sospetti non verificati: dummy_hcd, turnip.
- **SLIMbus corretto nel kernel** (patches/kernel/0051, work/camera/slim-qcom-ngd-ctrl.ko): attesa QMI dell'ADSP
  30 s invece di 1 s, tx_lock non tenuto durante qcom_slim_ngd_down (deadlock ABBA con clk_prepare), trasmissioni
  rifiutate con controller DOWN. Provato su 0.4.17 (vendor_boot work/camera/vendor_boot-0.4.17-slimfix.img): ok.
- **0.4.21** (hook v0.4.21.sh, base 0.4.20, VB_DROP del modulo nei due percorsi del ramdisk): modulo SLIMbus,
  riavvio ADSP di riserva solo dopo 3 min (max 2), app 2.3.1. Compilata e verificata nei contenuti; DA PROVARE la
  sospensione (spegni schermo, aspetta, riaccendi, senza cavo) prima di pubblicare.
- **RESET AL RISVEGLIO RISOLTO (30/11)**: gbos-uvcd teneva aperta libcamera -> nodo video CAMSS aperto -> VFE/CSID,
  clock e TITAN_TOP sempre accesi; dopo una sospensione lunga dpu_encoder_frame_done_timeout (schermo nero) o reset.
  Trovato per esclusione con il servizio bloccato all'avvio (bind di uno script vuoto su /vendor/bin/gbos-camera.sh
  prima di sys.boot_completed): solo camcc ok, camcc+camss reset. Correzione: CameraManager aperto solo durante gli
  stream (a riposo camss runtime suspended, GDSC off). Nota: il wakelock 'AudioMix' (stream audio di SystemUI sempre
  aperto) impedisce spesso la sospensione: da indagare (batteria).
- **0.4.22** (hook v0.4.22.sh, base 0.4.21, mai pubblicata come la 0.4.21): gbos-uvcd corretto, app 2.3.2, changelog
  unico e completo 0.4.22 (al posto delle voci 0.4.19-0.4.21). Da pubblicare come EXPERIMENTAL.
- **Reset casuali con la fotocamera NON risolti (30/11 sera)**: anche con camcc a un solo dominio MMCX (titan_top ora
  figlio di mmcx), senza regulator-always-on su camera_vdig e con gbos-uvcd che chiude libcamera, il tablet si
  resetta (anche a schermo acceso). PMIC: 0x8C9=0x08 e PS_HOLD anche dopo un riavvio normale (non informativo).
  pstore: la RAM non sopravvive bene al reset (header corrotti), nessun log del crash. Bisezione fatta: senza stack
  camera stabile; solo camcc stabile; camcc+camss reset (a quel tempo con i difetti DT poi corretti).
  Modifiche DT camera tenute nel sorgente (sm8150-xiaomi-nabu-camera.dtsi) per quando si riprende.
- **0.4.23** (hook v0.4.23.sh, base 0.4.22): fotocamera TOLTA (DTB 0.4.17 work/camera/sm8150-xiaomi-nabu-nocam.dtb,
  niente gbos-camera.rc), resto della 0.4.22, app 2.3.3, changelog unico 0.4.23. Da provare per stabilità.
- **RESET RISOLTI (30/11 sera)**: con il DTB corretto (patches/kernel/0052: camcc solo MMCX, camera_vdig senza
  always-on) la 0.4.22 ha girato 1 h 30 con 2 sospensioni profonde senza reset. 0.4.23 = 0.4.22 + quel DTB (hook
  v0.4.23.sh, app 2.3.3, changelog unico 0.4.23). Riserva senza fotocamera: release/googlebook-nabu-v0.4.23-nocam.
- Nota prove a mano: debug.gbos.rootshell=0 uccide anche i processi avviati dalla shell di root (gbos-uvcd, log).
- **CAUSA PROBABILE DEI RESET CON LA FOTOCAMERA (30/11 notte)**: il driver camss importato da nabu-camera (CFM880)
  aveva perso l'upstream 164202f68203 "Power pipeline only when streaming": ogni open() di un /dev/video* CAMSS
  accendeva VFE+CSID (GDSC, clock al massimo, reset CSID). Il provider USB di Google (Rust, v4l2r) sorveglia /dev con
  inotify e apre OGNI nodo video per il querycap, all'avvio e a ogni nodo nuovo: spiega la bisezione "camcc+camss
  reset" anche con gbos-uvcd fermo. Altri difetti, corretti da VibeOS (github.com/pulpoff/linux-nabu, stesso
  tablet): nodi video registrati prima dei pad delle altre linee VFE -> oops in camss_find_sensor all'open (inotify)
  col lock di alimentazione VFE tenuto; CSID che fallisce l'accensione lascia il VFE acceso per sempre.
  Patch 0053-0056 (ramo nabu di work/src/ack), modulo work/camera/qcom-camss.ko (vecchio: qcom-camss.ko.0050).
  Compilare solo il modulo: make -C work/src/ack O=$PWD/work/kernel-build ARCH=arm64 LLVM=1 LLVM_IAS=1
  KBUILD_GENDWARFKSYMS_STABLE=1 drivers/media/platform/qcom/camss/qcom-camss.ko (PATH con clang-r536225; O= ASSOLUTO).
  **0.4.24** (hook v0.4.24.sh, base 0.4.23) = 0.4.23 + modulo camss corretto. App invariata (2.3.3: il Bentornato
  mostra ancora le note 0.4.23; voce 0.4.24 già nel CHANGELOG-en). DA PROVARE: standby ripetuti e cambi fotocamera.
  Nota VibeOS: l'encoder Iris resetta il tablet (da noi venus non è caricato: non abilitarlo senza prove).
- **SPEAKER MUTI DALLA 0.4.21 (30/11 notte) — causa: patch 0051**: xfer_msg rifiutava tutto con state == DOWN, ma
  l'accensione del controller parte da DOWN e il primo messaggio (capability, qcom_slim_ngd_master_worker) passa di
  lì: "capability TX failed:-100", WCD934x "Failed to get logical address", "--- no soundcards ---", anche dopo il
  riavvio di riserva dell'ADSP. Senza scheda AudioFlinger non ha un'uscita vera: i video vanno più veloci (segnalato
  da un utente). Corretto con 0057 (flag in_ssr solo durante SSR/PDR giù; se il QMI arriva dopo 30 s il worker viene
  rilanciato da new_server; niente doppia accensione). Modulo work/camera/slim-qcom-ngd-ctrl.ko (vecchio: .ko.0051).
- **ADSP e TFTP all'avvio**: all'avvio a freddo l'ADSP (gbos-dsp-start.sh, on boot, ~15,4 s) parte prima di
  gbos_tqftpserv (~17 s): sysmon "timeout waiting for subsystem event response" a 21/27 s e il servizio QMI SLIMbus
  (769) non compare MAI (qrtr-lookup su nodo 5); dopo un riavvio dell'ADSP con tqftpserv attivo compare in 0,1 s.
  Fermare tqftpserv e riavviare l'ADSP ha RESETTATO il tablet. Ci sono due server TFTP: vendor.tftp_server (Qualcomm,
  della ROM mica, class core, /vendor/rfs/msm/adsp) e gbos_tqftpserv. scripts/dsp/gbos-dsp-start.sh (0.4.25) avvia
  rmtfs+tqftpserv prima dei DSP. NON sostituire slim-qcom-ngd-ctrl a caldo (rmmod/insmod): il tablet si riavvia.
- **0.4.25** (hook v0.4.25.sh, base 0.4.24, VB_DROP con lo slim corretto): da provare: scheda audio entro ~30 s
  dall'avvio senza riavvii dell'ADSP, poi gracchio. Vendor_boot di prova: work/audio-fix/vendor_boot-0.4.24-slimfix2.img.
- **Gracchio, piste**: Sailfish nabu (github.com/sailfish-on-nabu/sfos-nabu-native, inputs/alsa/HiFi.conf):
  modalità diretta, Digital PCM Volume 577 (-30 dB) con volume host basso, Analog 6, PCM Soft Ramp 4ms, filtro
  passa-alto 200 Hz (meno rumore); slot TDM 32 bit/campioni 24 (già nostra 0043). Noi: DSP di protezione, 817/10.
- **RESET ALLO SPEGNIMENTO SCHERMO CON L'AUDIO ATTIVO (30/11 notte)**: le prove di standby "stabili" della 0.4.22-0.4.24
  erano tutte SENZA scheda audio (bug 0051). pm_test=devices (scratchpad pmtest.sh: echo devices >
  /sys/power/pm_test; echo mem > /sys/power/state, log in /data/local/tmp) ha mostrato al risveglio
  "cam_cc_camnoc_axi_clk status stuck at 'off'" in cci_resume: la CCI veniva riaccesa e programmata anche se era in
  runtime suspend con TITAN_TOP spento. Corretto con pm_runtime_force_suspend/resume (patches/kernel/0058, modulo
  work/camera/i2c-qcom-cci.ko, vecchio .ko.old): pm_test di nuovo pulito. Sostituibile a caldo: kill gbos-uvcd,
  rmmod qcom_camss ov13b10 ov8856 cn3927 i2c_qcom_cci, insmod nuovo + quelli di /vendor/lib64/gbos-camera/modules.
  Resta: lo SLPI va in crash a ogni risveglio (sensor_process frpc_dsp err_qdi.c:964), recuperato da remoteproc.
  DA PROVARE: standby vero (schermo spento, senza cavo) con la 0.4.26NT.
- **CANALI DI AGGIORNAMENTO (app 2.4.0, dalla 0.4.26NT)**: versione con suffisso = canale: x.y.z stable, x.y.zE
  experimental, x.y.zNT untested (UpdateChecker.compare: stesso numero NT < E < stable). Server: channels/<canale>.json
  (+.sig) firmati; latest.json = stable (o LEGACY_LATEST=1, per portare le app 2.3.x ai canali). publish.sh ricava il
  canale dalla versione, allega problemi noti da docs/known-issues.json (since <= v < fixed, risolti = fixed == v) e
  genera da solo gli incrementali dalle versioni in cima ai canali e dalle ultime 5 di work/published.log.
  DRY_RUN=1 = prova senza caricare. Promozione senza modifiche: GBOS_VER=0.4.26E con hooks/version.sh
  (patch_release da release/...0.4.26NT). App: pillola "Update channel" + scheda dei canali, problemi noti con
  etichette di gravità; changelog del Bentornato per numero senza suffisso. Installata via adb l'app perde la
  priorità sul SYSTEM_UPDATE_SETTINGS di GMS (solo da immagine di sistema vale priority 10).
- **"Could not select the new slot" (utente, 0.4.12)**: `gbos-slot show` -> "/dev/block/sde: GPT di riserva assente o
  diversa dalla primaria: non tocco niente". gbos-slot (0.4.26) ora segue la primaria: riserva diversa -> riallineata
  (log con le voci diverse), assente/corrotta -> cercata anche all'ultimo settore e ricostruita solo se la posizione
  è sicura (alt = ultimo settore, voci dopo l'ultima partizione utilizzabile), altrimenti solo primaria. Prove su
  immagini finte (scratchpad gpt/mkgpt.py ok|diff|nobackup + check.py) e `show` sul tablet vero: ok. Chi ha la
  versione vecchia usa ancora il suo gbos-slot a fine OTA: deve passare una volta dall'installer (oppure, con la
  root shell, dopo l'errore: gbos-slot nuovo in /data/local/tmp e `set-active <altro slot>`, poi riavvio).
- **Dual boot Windows/Linux e gbos-slot**: guida WOA (github.com/erdilS/Port-Windows-11-Xiaomi-Pad-5): sgdisk
  --resize-table 64 + parted su sda (userdata ridotta, esp/win dopo), e "fix-gpt" per Windows 24H2 = fixgpt della
  recovery ArKT-7 (gdisk x/j/k su sda..sdf: voci primarie al settore 2, voci di riserva subito prima dell'intestazione):
  Windows 24H2 sposta le voci della GPT (rischio EDL). Guide Linux (linux-on-nabu, pocketblue, Kumar-Jy): solo userdata
  su sda + partizioni nuove. gbos-slot ora: voci fuori posto riportate nella posizione standard quando il disco va
  scritto (se lo spazio è libero, altrimenti aggiornate dove sono: MAI rifiutare, chi ha Windows/Linux deve poter
  aggiornare), riserva trovata anche all'ultimo settore con alt aggiornato. Prove: scratchpad gpt/mkgpt.py modi
  ok/diff/nobackup/linux/win24h2/winodd/altwrong + andata e ritorno a->b. L'OTA sostituisce il boot Android: chi usa
  WOA Helper deve rifare il backup del boot, chi usa DualBootKernelPatcher deve ripatcharlo (problema noto
  dualboot-after-update).
  Layout GPT Xiaomi (letto dal tablet, sda..sdf): voci primarie al settore 2, voci di riserva a ultimo settore -
  (primo utilizzabile - 2) (4 settori su sda/sdb/sdc/sde, 1 su sdd/sdf), non subito dopo le voci. gbos-slot non sposta
  MAI le voci di riserva; ricostruisce la riserva in quella posizione. Collaudo: copie sparse delle GPT reali
  (scratchpad realgpt/ + cmpslot.sh sul tablet): vecchio /vendor/bin/gbos-slot e nuovo danno dischi IDENTICI byte
  per byte in a->b->a. Binario per prove a mano: release/gbos-slot-0.4.26/gbos-slot (+SHA256SUMS).
- **RESET SOSPENSIONE/RISVEGLIO CON L'AUDIO (1/12, ancora sulla 0.4.26NT)**: pm_test fino a "platform" pulito (s2idle
  non ha processors/core); nessuna RTC registrata (rtc_pm8xxx caricato ma niente /sys/class/rtc): niente risveglio
  automatico, la sospensione vera richiede il tasto power. Analisi del codice: soundwire-qcom (WCD934x, registri e
  hclk via SLIMbus) senza callback di sistema -> resta attivo con autosuspend 3 s pendente mentre slim-qcom-ngd-ctrl
  viene force-suspended (QMI power off, ADSP spegne il bus); autosuspend tardivo / swr_wake_irq (accetta -EACCES)
  -> slim_do_transfer ignorava l'errore di pm_runtime_get_sync -> trasferimento su hardware spento -> reset.
  Patch 0059: soundwire-qcom SET_SYSTEM_SLEEP_PM_OPS(force_suspend/resume) + upstream 6c067677192f; slimbus
  messaging rifiuta con -EACCES. Moduli strippati in work/audio-fix/0.4.27/ (vendor_boot lib/modules/; nella cartella
  della versione sono link). 0.4.27NT (hook v0.4.27.sh, base 0.4.26NT, app 2.4.1). DA PROVARE: standby ripetuti.
  Anche: ln8000_charger interroga l'I2C ogni secondo anche in sospensione (WARNING i2c "transfer while suspended",
  bloccato dal core) -> da correggere (cancel_delayed_work in suspend). gbos-ota: un --cancel viene trattato come
  download bloccato e ritentato (per annullare: stop gbos_ota, update_engine_client --cancel/--reset_status, rm status).
- **CAUSA VERA DEI RIAVVII IN STANDBY (1/12)**: pstore questa volta ha conservato il log (/sys/fs/pstore/console-ramoops-0,
  testo in parte corrotto, "ECC: ... unrecoverable blocks"; ramoops 8 MB a 0xa1600000, leggere SUBITO dopo il riavvio):
  "Kernel panic - not syncing: Asynchronous SError Interrupt" nel composer (android.hardware...), writel in
  dpu_hw_setup_clk_force_ctrl <- _dpu_vbif_setup_clk_force_ctrl <- dpu_plane_sspp_update_pipe <- commit_planes <-
  drm_mode_atomic_ioctl, registro MDP_TOP+0x2ac. dpu_core_perf_crtc_update senza CRTC attivi faceva
  dev_pm_opp_set_rate(dev, 0) a metà commit: voto MMCX tolto (resta solo low_svs di dispcc) ma clock MDP alla
  frequenza di prima -> sottovoltaggio -> SError. Anche dpu_runtime_resume riaccendeva i clock senza ripristinare il voto.
  Patch 0060, msm.ko (strippato) in work/display-fix/0.4.28/ (vendor_boot lib/modules/msm.ko). 0.4.28NT (hook
  v0.4.28.sh, base 0.4.27NT). Le correzioni CCI (0058) e audio (0059) restano ma probabilmente NON erano la causa:
  i tempi cambiavano solo la frequenza del crash. DA PROVARE: molti spegnimenti/accensioni dello schermo.
- **STANDBY LEGGERO (1/12, 0.4.29NT)**: registro kmsg continuo su /data (scratchpad kmsglog.sh: dmesg -w + sync ogni s):
  i reset avvengono all'INGRESSO in s2idle (ultima riga suspend_notification_service, nessun panico, pstore vuoto),
  anche con ADSP spento e anche senza moduli camera + SLPI; succede anche sulla 0.4.22 stabile. Con il wakelock del
  kernel gbos_light_standby (echo > /sys/power/wake_lock) nessun reset in più spegnimenti, anche lunghi. gbos-ota lo
  tiene finché files/ota/light_standby != 0 (interruttore "Light standby" in Settings for tablet > Power mode,
  attivo per default), app 2.4.2. Causa vera della sospensione profonda ancora da trovare (prossimi sospettati:
  Wi-Fi/BT, touch nt36523, ln8000, display). Batteria a schermo spento con lo standby leggero: da misurare.
- **PANICO SERROR DEL DISPLAY, CAUSA (1/12, 0.4.30NT)**: altri due panici in pstore (0.4.22 e 0.4.29NT, il secondo una
  readl) sempre su MDP_TOP+0x2ac in dpu_hw_setup_clk_force_ctrl, quasi sempre all'ACCENSIONE dello schermo e a cavo USB
  staccato. msm_mdss vota il config NoC verso MDSS (sm8150_data.reg_bus_bw = 76800) solo se nel DT c'è il percorso
  "cpu-cfg": su sm8150 mancava (anche upstream). Aggiunto <&gem_noc MASTER_AMPSS_M0 0 &config_noc SLAVE_DISPLAY_CFG 0>
  (patch 0061, DTB work/display-fix/0.4.30, unica differenza dal DTB in uso). Con l'USB collegato era l'USB a tenere
  acceso CNOC: per questo col cavo il crash era raro. La 0060 (voto MMCX in dpu) probabilmente era innocua/inutile.
  Servizio gbos_kmsglog (scripts/debug/gbos-kmsglog.sh): log del kernel di ogni avvio in /data/vendor/gbos-kmsg/
  (ultimi 5, + copia di pstore). Standby leggero ancora attivo: i reset all'ingresso in s2idle potrebbero avere la
  stessa origine, da verificare spegnendolo dopo qualche giorno senza riavvii.
- **CORREZIONE: l'ipotesi cpu-cfg della 0.4.30 era SBAGLIATA**: in interconnect_summary 29 nodi, qhs_display_cfg
  compreso, restano al voto massimo dell'avvio (sync_state dei provider icc mai avvenuto): il bus dei registri del
  display era già sempre acceso. Il voto di MDSS (76800) ora c'è ma non cambia niente. Panico ancora sulla 0.4.30NT.
- **0.4.31NT: MDSS GDSC senza HW_CTRL** (dispcc-sm8250.c, patch 0062, work/display-fix/0.4.31/dispcc-sm8250.ko in
  vendor_boot): con HW_CTRL il core MDSS spegne da solo il suo dominio quando gli sembra inattivo; il driver msm
  (runtime PM attivo) accede poi ai registri di un blocco spento -> SError al primo accesso di un commit a schermo
  spento/appena acceso. Downstream Qualcomm riporta il GDSC in controllo software prima di accedere ai registri;
  mainline no. DA PROVARE a cavo staccato.
- **0.4.31NT RITIRATA -> 0.4.32NT**: senza HW_CTRL sul MDSS GDSC, alla riaccensione i comandi DCS al pannello falliscono
  (panel-novatek-nt36523: "sending dcs data ff 10 failed: -22", "failed to initialize panel"), poi frame done timeout,
  irq timeout dell'INTF video allo spegnimento, doppio spegnimento di panel/DSI PHY, "Runtime PM usage count
  underflow" e ae00000.display-subsystem in runtime status "error": schermo nero fino al riavvio. Il controllo
  hardware serve alla sequenza del pannello dual DSI. 0.4.32NT = 0.4.31NT con il dispcc-sm8250.ko originale (estratto
  dalla vendor_boot della 0.4.30NT), commit revert nell'ack. Panico SError ai registri del display: ANCORA APERTO.
  Idea per dopo: HW_CTRL_TRIGGER + dev_pm_genpd_set_hwmode(false) solo durante i commit (enable/disable_commit).
- **0.4.33NT (1/12): vendor_boot IDENTICA alla 0.4.25** (verificato file per file nella ramdisk + DTB). Gio: sulla 0.4.25
  appena formattata un solo riavvio (prima del setup), sulla 0.4.32NT molto frequenti. Annullate nel sorgente 0060 (voto
  MMCX in dpu) e 0061 (cpu-cfg); msm.ko, slimbus.ko, soundwire-qcom.ko estratti dalla vendor_boot 0.4.25
  (work/display-fix/0.4.33/), DTB work/camera/sm8150-xiaomi-nabu.dtb. La 0059 (audio in sospensione) resta nel
  sorgente ma NON nella build. Restano nel sistema: standby leggero, gbos_kmsglog, CCI 0058, camss 0053-0056 (vendor),
  gbos-slot, app 2.4.2. Se la 0.4.33NT è stabile come la 0.4.25, il peggioramento veniva dalle 0059/0060/0061.
- **CAUSA VERA DEI RIAVVII ALLO SCHERMO (1/12, trovata e provata)**: con drm.debug=0x06 sulla vendor_boot senza HW_CTRL:
  all'accensione "mdss_gdsc status stuck at 'off'" (gdsc_enable <- genpd_power_on <- dpu_kms_enable_commit), poi
  "msm_dsi_phy_enable: resource enable failed, -16", "Power on failed", DCS -22, schermo nero. MDSS_GDSC è sottodominio di
  MMCX senza stato di prestazione; il voto low_svs su MMCX è di dispcc (required-opps), che dopo il probe fa
  pm_runtime_put e a schermo spento si sospende -> MMCX a livello 0 (pm_genpd_summary: mmcx off-0) -> il GDSC non può
  accendersi. In HW_CTRL l'errore passava inosservato e il primo accesso MDSS dava SError/panico o reset silenzioso
  (la diagnostica 0063 vedeva il GDSC "collassato": in realtà mai acceso). fw_devlink non crea il link runtime-PM
  mdss->dispcc per il ciclo dispcc<->PHY DSI ("Fixed dependency cycle(s)"). Prova: echo on > /sys/devices/platform/
  soc@0/af00000.clock-controller/power/control -> mmcx on 256 -> accensioni pulite, nessun errore.
  Correzione 0065 (dispcc-sm8250.c): per qcom,sm8150-dispcc niente pm_runtime_put dopo il probe (dispcc sempre attivo)
  + MDSS GDSC senza HW_CTRL. 0063/0064 annullate (msm.ko originale). 0.4.35NT (hook v0.4.35.sh, base 0.4.33NT).
  Costo: MMCX sempre almeno a low_svs. DA FARE: provare a togliere lo standby leggero (i reset in s2idle potrebbero
  avere la stessa causa) e misurare la batteria; eventuale soluzione più fine = device_link mdss->dispcc PM_RUNTIME.

## Fotocamera 0.4.36 (01/12 sera) — RIAVVII AL CAMBIO FOTOCAMERA RISOLTI + QUALITÀ
- **Riavvio al cambio fotocamera (anche 0.4.35 di serie, al 2°-3° cambio)**: BUG list_add su `uvc_video.req_free`
  di usb_f_uvcb (offset trovato con pahole: indirizzo del crash = uvc_device + 0x698 video + 224 req_free). In bulk
  l'host smette di leggere senza avvisare, le richieste restano in dummy_hcd e si completano nello stream successivo
  mentre uvc_video_alloc_requests ricrea req_free senza lock. Correzione in uvcg_video_disable: usb_ep_disable +
  usb_ep_enable (annulla le richieste) e attesa dei completamenti che hanno preso last_buf (contatore `completing`).
  Sorgente del modulo ora in scripts/camera/uvcb/ (build: make -C work/src/ack O=work/kernel-build ... M=work/src/uvcb).
- **libcamera simple, stop**: richieste con buffer finiti ma metadati IPA mai arrivati -> ASSERT(queuedRequests_.empty())
  -> gbos-uvcd moriva (8 stop su 12 con la libcamera della 0.4.35). completeStalledRequests() in stopDevice.
  Diff completo in patches/libcamera/0001-...patch (include helper sensori, FRAME_DURATION, Awb strength).
- Prova: 41 cambi fotocamera nell'app senza riavvii né errori (modulo + libcamera + gbos-uvcd nuovi).
- **Qualità**: messa a fuoco era ferma (cn3927 a 0) -> autofocus a contrasto in gbos-uvcd (Tenengrad su blocchi 2x2,
  attesa esposizione stabile, scansione 0..900 passo 75 poi fine ±60 passo 20, nuova scansione se la scena cambia);
  ov13b10 guadagno digitale 2,5x di default -> 1x; LIBCAMERA_SIMPLE_FRAME_DURATION_US=33333 (esposizione fino a
  33 ms invece di 13); contrasto 1,4 e saturazione 1,2 (controlli IPA da gbos-uvcd); tuning: blackLevel 4096,
  Awb strength 0.8 (grey world pieno = viola sulle scene calde), CCM identità (serve per la saturazione).
- Strumenti: gbos-libcam accetta "rear"/"front" (gli indici di libcamera cambiano a ogni avvio) e GBOS_CONTRAST/...
- gbos-kmsglog: log numerati per avvio (kmsg-NNNNN-...): con l'ora sbagliata `ls -t` cancellava il log del crash.
- DA FARE: anteprima ruotata 90° (il provider USB dichiara sempre orientamento 0: serve display landscape nativo,
  ro.surface_flinger.primary_display_orientation=ORIENTATION_90, provabile al volo con setprop da root perché oggi
  non è impostata); selfie salvati capovolti di 180°; anteriore scura/bluastra al buio.
- DA FARE: supporto Pad 5 aggiornati a 12/512 GB UFS 4.0 (commit di riferimento overcast302/linux decfa053).
- PROSSIMA RELEASE "MICROFONO" (richiesta di Gio, 01/12): insieme al microfono rimettere patches/kernel/0059 (SoundWire
  in sospensione di sistema + SLIMbus che rifiuta i trasferimenti a controller spento; è nel sorgente ma fuori dalle
  build dalla 0.4.33, era stata sospettata dei riavvii in sospensione) e il supporto ai Pad 5 con storage modificato
  12/512 GB UFS 4.0 (overcast302/linux decfa053). Microfono, ricetta Xiaomi (stock mixer_paths_overlay_static.xml):
  speaker-mic = ADC1 -> AMIC MUX6 -> ADC MUX6=AMIC -> CDC_IF TX6 MUX=DEC6 -> AIF1_CAP Mixer SLIM TX6, SLIM_0_TX
  Channels One, MultiMedia1 Mixer SLIM_0_TX, ADC1 Volume 5; handset-mic aggiunge ADC3 -> DEC5 -> SLIM TX5 (Two).
  Sospetto principale del "solo rumore": MIC BIAS (DT: AMIC1->MIC BIAS3, AMIC3->MIC BIAS4, non verificato).

## Microfono (01/12 sera) — stato
- Catena MIUI giusta e PROVATA (registrazioni vere in work/audio-fix/mic/, boot delle 17:5x): ADC3->AMIC MUX5->ADC MUX5=AMIC
  ->CDC_IF TX5=DEC5->AIF1_CAP SLIM TX5 e ADC1->...->DEC6->TX6, sempre ENTRAMBE le porte (con una sola, cambiando porte fra due
  catture, ADM_CMD_DEVICE_OPEN errore 2 e DSP rovinato fino al riavvio). In gbos-audio-route.sh (mic_on).
- Rumore "elettrico" nel Registratore = ingresso FM Tuner finto dell'HAL AIDL di esempio (StreamPrimary usa lo stub per
  IN_FM_TUNER/IN_TELEPHONY_RX); il Registratore preferisce un ingresso non interno. Tolti in
  scripts/audio/etc/primary_audio_policy_configuration.xml (va in /vendor/etc). L'HAL ignora l'address del mic ("bottom"):
  apre SEMPRE card 0 device 0 sia per altoparlanti che per microfono.
- q6asm-dai/q6routing (mainline) NON reggono riproduzione e cattura sullo stesso frontend: stessa sessione ASM (la seconda
  open riceve il client della prima), close del routing per fedai (chiude la sessione sbagliata, ADM close errore 2), un solo
  port_id per sessione scritto da mixer RX e TX. Patch nel ramo nabu di work/src/ack (non ancora in patches/kernel):
  capture_session_offset=1 (cattura del FE N usa la sessione ASM N+1), q6routing_stream_close_session(), mixer
  "MultiMediaN Mixer <TX>" scrivono la porta nella sessione N+1. Con questa patch duplex+doppio prepare senza errori DSP.
  vendor_boot di prova: work/audio-fix/vendor_boot-0.4.36NT-mic.img (flashata su vendor_boot_b il 01/12).
- APERTO: dopo i riavvii delle 18:15 TUTTE le catture sono zeri esatti (anche col kernel di serie), il codec non apre le
  porte TX (nessun "Port Closed TX port"). In quegli avvii la scheda arrivava tardi (QMI wait timeout) e gbos-audio-route
  riavviava l'ADSP. Ipotesi: dopo il riavvio dell'ADSP il TX SLIMbus del WCD934x non funziona (RX sì). Da verificare in un
  avvio in cui la scheda arriva senza riavvio dell'ADSP. Strumento: scripts/audio/gbos-cap.c (env GBOS_CAP_*).
