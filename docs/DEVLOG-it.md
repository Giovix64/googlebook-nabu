# Googlebook OS su Xiaomi Pad 5 (nabu): piano di porting

Stato: 2026-11-27 notte, **Googlebook OS funziona sul Pad 5**: avvio completo, setup wizard sullo schermo intero, touch ok. Prossimo: GPU (vedi "DOVE RIPRENDERE").

## DOVE RIPRENDERE (2026-11-27 notte): Googlebook funziona, ora la GPU

**Funziona:** avvio fino a `sys.boot_completed=1`, setup wizard "Scegli una regione" a schermo intero con colori giusti, **touch** e navigazione, adb USB (debug non autenticato), shell di root (`adb forward tcp:2323 tcp:2323`, poi `TSH_HOST=127.0.0.1 TSH_PORT=2323 python3 -I scripts/nabu/tsh.py 'cmd'`).

**Build e flash:** `GBOS_DEBUG_PREINIT=light scripts/nabu/build_nabu.sh`. Modifiche a kernel/driver -> basta `fastboot flash vendor_boot_b work/nabu-android/vendor_boot.img` (istantaneo). Modifiche Android -> anche `fastboot flash super work/nabu-android/super.img` (lento; può incepparsi: Ctrl+C, accensione+vol giù, riprovare). Moduli: `scripts/kernel/build_modules.sh` (ramo `nabu` di `work/src/ack`).

**Correzioni chiave di stasera:**
- composer: `vendor.hwc.drm.device=/dev/dri/card0`; rimossi da mica `ro.vendor.hwc.drop_drm_master=1` (il composer rinunciava al master DRM -> commit "Permission denied") e `vendor.hwc.drm.force_ctm_handles_offset=1` (CTM Qualcomm)
- `system_heap` nel modules.load (senza `/dev/dma_heap` mediaswcodec crasha e system_server va in "rescueparty")
- `debug.hwui.renderer=skiagl` (HWUI su Vulkan/SwiftShader: assert queueCount < 2)
- touch: `nt36523_ts` caricato a `sys.boot_completed=1` (il chip è nel pannello: firmware caricabile solo a display acceso)
- **display dual DSI** (metà blu = colore di underflow del DPU, sfarfallio = underrun): backport da 6.14 del CTL attivo per sm8150 -> `patches/kernel/0001-drm-msm-dpu-backport-6.14-active-CTL-per-sm8150-dual.patch` (catalogo senza `DPU_CTL_SPLIT_DISPLAY` + `has_active_ctls`, un solo CTL in dpu_rm/dpu_encoder, `CTL_INTF_MASTER`, `needs_single_flush` falso con CTL attivo)

**BLUETOOTH (2026-11-28, da verificare):** HAL QTI di mica e suoi VINTF tolti; HAL Cuttlefish (APEX com.google.cf.bt, H4 su seriale `vendor.ser.bt-uart=/dev/gbos_bt`) collegato a hci0 del kernel da `gbos-btbridge` (scripts/bt/gbos-btbridge.c: canale HCI user <-> pty). Firmware qca/crbtfw32.tlv + crnv32*.bin (linux-firmware) anche nel ramdisk (btqca parte nel primo stadio). `hal_bluetooth_default` permissivo (TODO).
**RICARICA (2026-11-28, da verificare):** in Android il tablet si scaricava anche in carica (LN8000 è una pompa di carica solo per PD PPS; il caricatore SMB5 del PM8150B non aveva driver). Backport serie "smb5 support" di Casey Connolly (giugno 2025, qcom_pmi8998_charger -> qcom_smbx, API wakeup adattate al 6.12) + nodo `charger@1000` in pmic@2 nel DTS nabu (IRQ dalla disposizione SMB5: usb-plugin 0x13/4, bat-ov 0x12/2, wdog-bark 0x16/1, usbin-icl-change 0x13/7; ADC usb_in_i/usb_in_v_16). `qcom_smbx` nel modules.load.
**AGGIORNAMENTO 2026-11-28 (pomeriggio):**
- Penna: aggancio su GPIO 101/134 attivi bassi (confermato col lato giusto), ricarica P9418 funziona a cavo USB staccato (con cavo: EPT_OCP), limite di fine carica 85% (come Xiaomi, max 95), tipo power_supply UNKNOWN (niente falsa animazione di ricarica del tablet).
- App di sistema "Device helper" (apps/penstatus, package com.gbos.penstatus, system_ext/app): notifiche penna (da debug.gbos.pen scritto da gbos-pen-state.sh), tile "Rotate" (rotazione manuale, ricordata all'avvio, permesso WRITE_SETTINGS via appops) e tile "Flashlight" (file in Android/data -> gbos-torch.sh -> LED white:flash, driver leds-qcom-flash).
- SLPI acceso (slpi.mbn ricomposto da slpi_nb, avviato da gbos-dsp-start.sh). Rotazione automatica: mancano hexagonrpcd (registro sensori) + client SSC per l'LSM6DSO.
- Boot animation: product ricostruita (product_meta.json) con animazione originale modificata (scripts/bootanim/make_bootanim.py: "Xiaomi Pad 5 - nabu" / "ported by Giovix64 (AI help)", 2560x1600, ro.bootanim.set_orientation_0=ORIENTATION_270). Schermo nero lungo all'avvio: gki.modprobe di mica impiega ~20 s (7,8 s -> 29 s), da ottimizzare.

**PENNA (2026-11-28, DA RIPRENDERE):**
- Coordinate OK: firmware CSOT riporta la penna a 2x la risoluzione (NVT_PEN_SCALE 2 in nt36xxx.c), verificato con "Posizione puntatore".
- Ricarica: driver pen_dock + idtp9418 (da TwinbornPlate75/linux-nabu sm8150/7.3, adattati al 6.12) caricati, P9418 risponde su i2c17@0x3b, IRQ GPIO95 ok.
- ATTENZIONE: il rilevamento GPIO 50/70/169/171 (attivi alti) è stato misurato con la penna appoggiata sul LATO SBAGLIATO: probabilmente sono altri magneti (cover). Al prossimo test, penna sul lato giusto: confrontare /sys/kernel/debug/gpio (script /data/local/tmp/g.sh on|off) e con ogni probabilità tornare a 101/134 attivi bassi come nel DTS di riferimento (commit "pen-dock sui GPIO 50/70/169/171" da annullare).
- idtp9418: attese ping/ricarica portate a 5 s (commit, modulo in work/kernel-nabu, NON ancora nel vendor_boot flashato; si può provare a caldo con /data/local/tmp/idt.sh).
- Notifiche "Pen attached / Charging NN% / Fully charged": `cmd notification` da dominio vendor fallisce (Treble) e pubblica solo per l'utente 0; serve una piccola app di sistema (SDK Android da scaricare). Helper gbos-asuid pronto in scripts/pen/.
- Audio: funzionante in modalità ASP a -24 dB (solo prima tacca pulita); DSP di protezione da sistemare (calibrazione per altoparlante).

**AUDIO, AGGIORNAMENTO:** l'ADSP parte e `msm/adsp/audio_pd` è UP (PDR), APR/q6 si registrano, ma il servizio QMI SLIMbus dell'ADSP non risponde mai a select_inst (anche con 10 tentativi: patch "ritenta l'init QMI" in qcom-ngd-ctrl.c). PROSSIMA PROVA: aggiungere a `sm8150_domains` del kernel (drivers/soc/qcom/qcom_pd_mapper.c) i domini mancanti `adsp_sensor_pd`/`adsp_charger_pd` (o usare `adsp_root_pd_pdr`) come annunciava il pd-mapper userspace di mica, che c'era le 2 volte in cui la scheda è partita.
**AUDIO, STATO AL 2026-11-28 MATTINA (da riprendere):**
- La scheda si è registrata 2 volte (gli altoparlanti hanno suonato, gracchiando). Spesso invece SLIMbus NGD -> ADSP va in QMI timeout ("failed to select h/w instance", -110) e la scheda resta senza codec WCD9340. NON risolto da: pd-mapper di mica spento, demoni FastRPC di mica (vendor.adsprpcd, audioadsprpcd_audiopd) fermati, riavvio ADSP. Unico successo "a caldo": ADSP riavviato dopo che era partito col pd-mapper di mica attivo. Da indagare: sequenza pd-mapper/PDR (audio PD "avs/audio"), clock/power LPASS per SLIMbus, confronto con immagine di diagnostica (lì funzionava: niente servizi Android).
- Amplificatori CS35L41: firmware wmfw falliva per DMA GENI rotta su i2c7 ("Timeout resetting TX_FSM") -> `gbos,no-dma` (FIFO) + timeout I2C proporzionale alla lunghezza (patch in i2c-qcom-geni). Non ancora verificato (serve la scheda). Gracchiare = DSP con firmware a metà.
- `gbos-audio-route.sh` (DSP mode, -6 dB) riavvia una volta l'ADSP se a fine avvio manca la scheda: sembra non bastare.
- REGOLA: provare a caldo (push in /data/local/tmp + shell root) prima di chiedere flash. La shell telnet tronca comandi > ~70 caratteri: usare script spinti con adb push. Non riavviare l'ADSP con l'audio in uso (blocca il sistema).
- Percentuale batteria imprecisa: manca il profilo batteria Xiaomi nel fuel gauge (qcom_fg).
- Da fare dopo: penna (NVTCapacitivePen come stilo), ricarica penna (chip wireless da identificare), boot animation personalizzata, sensori (SLPI).

**AUDIO: SCHEDA REGISTRATA (2026-11-28, dal vivo):** la scheda "sm8150 - Xiaomi Pad 5" non compariva perché il pd-mapper userspace di mica (configurato per X1E) rispondeva al posto di quello del kernel (qcom_pd_mapper): dominio audio dell'ADSP non avviato, SLIMbus NGD in timeout QMI, codec WCD9340 assente. Fermato `vendor.pd_mapper` + riavvio ADSP -> scheda ok, `gbos-audio-route.sh on` ok (PCM Source DSP, Preload On). Nel build: `vendor.pd_mapper` disabled. Ricarica verificata: batteria a +1,35 A col caricatore da parete (la lettura usbin_i dell'ADC è sbagliata, ~0,3 A fissi).
**AUDIO (2026-11-28, da verificare):** firmware CS35L41 dalla ROM Xiaomi in `/vendor/firmware/cirrus/` (wmfw + prot .bin, per ora la calibrazione BR per tutti), tinyalsa (tinymix/tinyplay/tinypcminfo, NDK), `gbos-audio-route.sh on|off` lanciato a `sys.boot_completed`: MultiMedia1 -> QUAT_TDM_RX_0 -> 4 CS35L41 (DSP1 Preload, PCM Source DSP, DSP RX1/RX2 = ASPRX1/2).
**AUDIO (preparazione):** `gbos-dsp-start.sh` avvia ADSP/CDSP all'avvio. Prossimo (di giorno, con test d'ascolto): verificare la scheda "sm8150 - Xiaomi Pad 5", impostare il mixer (da UCM postmarketOS nabu) per la scheda 0 usata dall'HAL audio Cuttlefish (StreamAlsa), amplificatori CS35L41. Gli HAL di Ubuntu Touch (Halium, kernel 4.14 downstream) non sono riusabili.
**SENSORI:** tutti via SLPI -> serve hexagonrpcd + libssc + un HAL sensori nuovo: progetto a parte.

**BATTERIA (2026-11-28, da verificare):** l'HAL health di Cuttlefish dava valori finti (85%, in carica). Ora: driver fuel gauge `qcom_fg` portato da 6.14 (`CONFIG_BATTERY_QCOM_FG=m`, nel modules.load) + HAL health di mica (legge /sys/class/power_supply) avviato solo dopo il composer (apre card0: prima del composer ruberebbe il DRM master). Ricarica: solo default hardware del PMIC (ln8000 caricato, nessun driver smb5 per PM8150B) -> probabilmente lenta.

**WI-FI FUNZIONA (2026-11-27 notte, dal vivo):** `wlan0` (WCN3990, ath10k_snoc, firmware api 5, MAC casuale) e scansione reti da Android. Servivano: `rmtfs -P -r -s -o /dev/block/by-name` (sola lettura) e `tqftpserv` da linux-msm compilati con l'NDK (`scripts/wifi/build_qcom_userspace.sh`); `/dev/wlan` finto (char 1:3 = null, etichetta `vendor_wlan_device`, owner wifi) per l'HAL Wi-Fi cnss di mica. Nel build: `gbos-wifi.rc` (servizi nel dominio permissivo `vendor_qti_init_shell`: TODO domini veri). Da verificare dopo il flash del super insieme a Turnip.

**GPU FUNZIONA (2026-11-27 notte):** SurfaceFlinger e app su Turnip (Adreno 640), provato dal vivo. Servivano: libz/libdrm/libc++ statiche; `genfscon` sysfs_gpu su `ae00000.display-subsystem` (libdrm legge l'uevent); patch Mesa `src/util/u_gralloc/u_gralloc_fallback.c`: modificatore LINEAR per i buffer minigbm (senza, "failed to do deferred gralloc buffer bind"). Nel build: `/vendor/lib64/hw/vulkan.turnip.so`, `ro.hardware.vulkan=turnip`, APEX SwiftShader tolta. Da verificare dopo il flash del super.

**GPU, storico:** Turnip compilato (`scripts/gpu/build_turnip.sh`, Mesa main 27.0-devel, NDK r27c in `work/toolchain`). Test diretto con `scripts/gpu/vktest.c` (`work/tools/vktest`, carica l'HAL `HMI` e elenca le GPU): **"Turnip Adreno (TM) 640, Vulkan 1.3.368"** sul tablet, 1 coda per famiglia (HWUI su Vulkan resta impossibile: tenere `skiagl`). Prova dal vivo senza flash: `mount --bind` di Turnip sopra `/apex/com.google.cf.vulkan/lib64/hw/vulkan.pastel.so` (label `same_process_hal_file`) + `stop; start`. Primo tentativo fallito per `libz.so` non visibile dal namespace dell'APEX (SurfaceFlinger crasha, rescueparty) -> ora libz/libdrm/libc++ statiche, **da riprovare**. Poi integrare nel build (sostituire vulkan.pastel o nuovo `ro.hardware.vulkan`).

**Prossimo: GPU Adreno 640** (ora tutto su SwiftShader, lento). Piano:
1. Mesa **Turnip** (Vulkan) per Android con backend kernel **msm DRM** (non KGSL: i driver "AdrenoTools" già pronti sono per KGSL e qui non vanno): build con NDK + meson cross, `-Dvulkan-drivers=freedreno -Dfreedreno-kmds=msm -Dplatforms=android`, installato come `vulkan.<nome>.so` + `ro.hardware.vulkan`.
2. Allocatore: minigbm con backend `msm` vero (oggi è il backend dumb con il nome patchato `vkms`->`msm`) oppure tenere il dumb se Turnip importa i buffer.
3. GL: ANGLE sopra Turnip (già `ro.hardware.egl=angle`), poi `debug.hwui.renderer` di nuovo predefinito (skiavk) se Turnip espone >=2 code.
4. Firmware GPU già caricati (`qcom/a630_sqe.fw`, `a640_gmu.bin`); verificare zap shader (`qcom/sm8150/xiaomi/nabu/a640_zap.mbn`).

**Ancora aperti:** Bluetooth (manca `qca/crbtfw32.tlv`), crash bootanimation (JIT SwiftShader), Wi-Fi, audio, sensori, ricarica in Android non verificata, debug da togliere (adb non sicuro, root shell, data senza cifratura, dominio permissivo).

## Fase 4 (storico): Googlebook OS sul tablet (2026-11-27 sera) - DOVE RIPRENDERE

Builder: `scripts/nabu/build_nabu.sh` (boot, vendor_boot, super per lo slot b; `GBOS_SLOT=a` per l'altro). Flash: `fastboot flash boot_b/vendor_boot_b/super`, `erase userdata/metadata`, `set_active b`. Ubuntu Touch è stato cancellato (autorizzato). `dtbo_b` vuota.

**Risolto:** fstab di primo stadio (le voci raw boot/init_boot/vendor_boot/vbmeta vanno tolte, un vecchio sed creava `slotselect=boot`); partizioni di super nello slot da cui si avvia; adb key in `/adb_keys` del ramdisk; `vendor.usb.controller=a600000.usb`; allocatore minigbm estratto dall'APEX con `vkms`->`msm` (dumb buffer) + SwiftShader.

**Stato:** con il pre-init di debug (`GBOS_DEBUG_PREINIT=1`, `scripts/nabu/preinit.sh` + PC `scripts/nabu/kmsg_listen.py`) il primo stadio monta tutto (system/vendor/product/system_ext/dlkm/metadata) e arriva a `init: Loading SELinux policy`, poi il tablet resta acceso con retroilluminazione ma il log si ferma (dopo la policy il processo di log non può più leggere /proc/kmsg) e l'USB viene resettata. **Senza pre-init** (anche con pre-init "light" e modules.load cronologico): logo Mi -> schermo nero senza retroilluminazione, nessun USB.

**Prossimi passi suggeriti:**
1. Capire la differenza fra pre-init completo e senza: il completo aspetta ~20 s prima di Android (il "light" no). Provare il pre-init "light" con `sleep 20` prima di `exec /init.real`: se funziona è una questione di tempi (probe differiti / firmware), poi trovare quale.
2. Per avere log nel secondo stadio: scrivere dmesg/logcat su una partizione raw libera (es. `logdump` sda26) da un servizio vendor `.rc`, e leggerla poi con l'immagine di diagnostica (`work/nabu-debug`).
3. Poi: Turnip (Mesa) + minigbm msm veri al posto di SwiftShader, audio CS35L41, Wi-Fi (rmtfs/tqftpserv/pd-mapper).

## Risultati della fase 3: primo avvio sul Xiaomi Pad 5 (2026-11-27)

Immagine di diagnostica (`scripts/nabu/build_debug_boot.sh`, init `scripts/nabu/debug-init.sh`): `boot.img` v3 con il **kernel firmato di Google** (mica, ricompresso gzip, 17,4 MiB con il ramdisk, sotto il limite ABL di ~34 MiB) + `vendor_boot.img` v3 con DTB nabu e moduli. Flashata **solo sullo slot b** (`boot_b`, `vendor_boot_b`, `dtbo_b` cancellata, `set_active b`), Ubuntu Touch intatto sullo slot a. Accesso dal PC: rete USB NCM (PC 172.16.42.2 via connessione NetworkManager `gbos-nabu-usb`, tablet 172.16.42.1) + `scripts/nabu/tsh.py` (telnet). Niente viene scritto sullo storage del tablet.

**Funziona sull'hardware vero:**
- kernel `6.12.81-android16-6` di Google, 8 core Kryo 485 (`0x804` ×4 + `0x805` ×4), feature CPU come previsto, 5,4 GB RAM
- **97 moduli** caricati automaticamente dal device tree (mdev in modalità demone: il GKI non ha `CONFIG_UEVENT_HELPER`)
- **UFS**: `sda` 117 GB (super = sda23 8,5 GB, userdata = sda31 107 GB), sdb–sdf
- **USB**: gadget ACM + NCM su `a600000.usb`
- **Display**: msm DPU + dual DSI + pannello NT36523 + retroilluminazione KTZ8866 → `card0-DSI-1`, **1600×2560@120**, immagine di prova KMS (`scripts/nabu/drmtest.c`) **visibile sullo schermo**
- GPU Adreno 640 registrata (`renderD128`), manca il firmware (`qcom/a630_sqe.fw`, GMU, zap)
- caricatore LN8000 (legge VBAT/VIN)

**Compatibilità dei moduli con il kernel di Google** (`scripts/kernel/check_crc.py`): 20.743 CRC dei simboli del nucleo uguali, 0 diversi. Servivano: Clang r536225 identico, `KBUILD_GENDWARFKSYMS_STABLE=1` (CRC "stabili" del KMI Android), `CFI_ICALL_NORMALIZE_INTEGERS=y` e `EXTENDED_MODVERSIONS=y` (attivati da Rust nel kernel di Google), e le **copie firmate di Google dei moduli GKI** (`MODULE_SIG_PROTECT` rifiuta copie non firmate).

**Secondo avvio, con i firmware** (`work/nabu-firmware`, da ROM stock + linux-firmware; DSP ricomposti da `.mdt/.bNN` con `scripts/nabu/pil_squash.py`; touch: firmware CSOT `novatek_nt36523_k82_fw01` dal kernel Xiaomi, il pannello è CSOT perché il bootloader passa `dsi_k82_42_...` e `0x42` = CSOT):
- **touch** `NVTCapacitiveTouchScreen` + **penna** `NVTCapacitivePen` ✅ (modulo `nt36523_ts` e `spi-geni-qcom` caricati per ultimi)
- **tastiera cover** `Xiaomi Pad Keyboard` + `Mouse` ✅, tasti accensione/volume ✅, sensore cover (`gpio-keys`) ✅
- **ADSP** e **CDSP** `running` ✅ (serve `qrtr` + `qrtr-smd` caricati a mano: non sono dispositivi), **modem** `running` ✅ (va avviato a mano)
- **scheda audio** `sm8150 - Xiaomi Pad 5` registrata ✅, servizi APR/q6asm presenti
- **Bluetooth** `hci0` ✅
- **Wi-Fi**: `ath10k_snoc` pronto ma niente `wlan0`: il firmware WLAN passa dal modem e servono i demoni `rmtfs`, `tqftpserv`, `pd-mapper` (ci sono in Android, non nell'immagine di diagnostica)
- riavvio in fastboot da remoto: `scripts/nabu/reboot2.c` (`reboot(..., "bootloader")`)

**Da fare (vecchio elenco):** `ktz8866` non si carica da solo (caricato a mano: va forzato nell'init); firmware GPU/ADSP/CDSP/modem/Wi-Fi/BT dalla ROM stock (remoteproc, Wi-Fi ath10k e Bluetooth in attesa del firmware); touch NT36523 e SPI da caricare dopo; audio (scheda `sm8150` in attesa dei DAI dell'ADSP).

## Risultati della fase 2: Googlebook OS in QEMU con la CPU di nabu (2026-11-27)

Script: `scripts/qemu/build_vm.sh` (vendor, system_ext, super, disco, initrd), `run_vm.sh`, `vm_fresh.sh` (ciclo completo), `vm_adbkey.sh`, `vm_data.sh`, `vm_status.sh`, `screenshot.py`. Macchina: `-M virt -cpu cortex-a76 -smp 8 -m 6G`, TCG.

**Funziona, senza nessuna istruzione non supportata (0 SIGILL):** kernel GKI di Google, primo stadio con dm-verity, SELinux enforcing, apexd, KeyMint/Gatekeeper software, `/data`, zygote/ART, SurfaceFlinger con virtio-gpu, `system_server` fino a PackageManager pronto. `/proc/cpuinfo` nella VM: `0xd0b` (Cortex-A76), feature `fp asimd evtstrm aes pmull sha1 sha2 crc32 atomics fphp asimdhp cpuid asimdrdm lrcpc dcpop asimddp`, identiche a nabu.

**Modifiche necessarie, valide anche per nabu** (in `build_vm.sh`):
1. **Niente Trusty**: KeyMint/Gatekeeper/Secretkeeper/Weaver di mica vivono in una VM Trusty avviata da pKVM, che su nabu non esiste (EL2 occupato dall'hypervisor Qualcomm). Sostituiti con gli APEX software di Cuttlefish (`keymint.rust_nonsecure`, `gatekeeper.nonsecure`), etichette SELinux già presenti nella policy di mica. Bootconfig `androidboot.hypervisor.protected_vm.supported=false` (e `vm.supported=false`) così nessuna regola avvia la VM Trusty. StrongBox rimosso.
2. **`vendor_modprobe.sh`** imposta `vendor.all.modules.ready=1` solo se il primo modulo Qualcomm X1E si carica: senza, init resta bloccato per sempre su `wait_for_prop` in post-fs-data. Patch: lo imposta sempre.
3. **`gscd`** (chip di sicurezza Google) fermato in `on early-init` da `/vendor/etc/init/gbos-nabu.rc`.
4. **Allocatore grafico QTI** sostituito con **minigbm** (+ `mapper.minigbm.so`): l'allocatore Qualcomm rifiuta i buffer senza Adreno/KGSL e SurfaceFlinger va in SIGABRT.
5. **vendor ricostruito** con `scripts/build_erofs.py` (metadati da `scripts/erofs_meta.py`: etichette SELinux, uid/gid, capability; prova di andata e ritorno: 0 differenze). Montato senza AVB; super rifatto con `lpmake`.

**Solo per la VM:** disco NVMe (le etichette SELinux di mica conoscono `nvme*`, non `vda`); virtio-gpu + SwiftShader (`vulkan.pastel`) + moduli `virtio-gpu`/`virtio_input` di Cuttlefish 6.12.74 caricati sul kernel di mica 6.12.81 (stessa KMI `android16-6`: funziona); adb via vsock (`adb connect vsock:3:5555`, system_ext con `persist.sys.usb.config=adb` e `service.adb.listen_addrs=vsock:5555`); userdata senza FBE/checkpoint per leggere tombstone dal PC; userdata spostata e allargata a 24 GiB (`scripts/gpt_grow_part.py`), perché quella della recovery è di 4 GiB e si riempie.

**Problemi aperti trovati in VM:**
- `bootanimation` va in SIGSEGV: SwiftShader (JIT) ha bisogno di `execmem`, negato dalla policy. Solo VM: su nabu Turnip non usa JIT.
- Primo avvio lento sotto emulazione: PackageManager + dexopt (GmsCore) ~10 minuti.
- `/data` di 4 GiB piena → `timberslide` crasha, audioserver bloccato, watchdog di system_server su `AudioService.muteMicrophone`. Rifatto con userdata da 24 GiB: da verificare se il blocco audio sparisce.
- HAL audio Qualcomm "DRAS" (`audio.desktop-arpal`): su nabu andrà comunque sostituito.

## Risultati dell'analisi (2026-11-27)

Recovery `mica` 16693588 scaricata e verificata (MD5 `47a9db28…` coincide). File di lavoro in `work/`.

**Kernel** (`work/kernel/`)
- `6.12.81-android16-6-g08dd7534bf44-ab16287118-4k`, GKI arm64, clang 19, LZ4. Quindi **6.12, non 6.18** come sulle versioni Intel.
- Config: `ACPI` assente, `OF=y`, `EFI_STUB=y`, `ARCH_QCOM=y`, `SERIAL_QCOM_GENI=y`, `USB_DWC3_QCOM=y`, `PSTORE_RAM=y`, `SCSI_UFSHCD=y`.
- Driver Qualcomm tutti a moduli: `COMMON_CLK_QCOM`, `PINCTRL_MSM`, `DRM_MSM`, `SCSI_UFS_QCOM` non sono nel kernel. Possiamo fornire i nostri per SM8150.
- `MODULE_SIG=y` ma **`MODULE_SIG_FORCE` non impostato**: i moduli non firmati da Google si caricano. Ottimo per noi.
- `DEVTMPFS`, `VT`, `SIMPLEDRM` disattivati: niente console a schermo, i log vanno presi con pstore/ramoops o con il gadget USB.
- Cmdline interna: `kvm-arm.mode=protected`. Su nabu l'EL2 è dell'hypervisor Qualcomm, quindi pKVM semplicemente non parte.

**Boot** (`work/unpack/`)
- `boot` v4 (solo kernel), `init_boot` (ramdisk generico Android 17), `vendor_boot` v4 con 2 ramdisk e senza DTB.
- `dtb_a` e `keymaster_a` sono vuote nella recovery: il DTB di Dell arriva dal firmware di fabbrica. Per nabu useremo il nostro DTB.
- Primo stadio: 108 moduli in `vendor_ramdisk00`, tutti stack Qualcomm "msm" per X1E80100 (`gcc-x1e80100`, `pinctrl-x1e80100`, `dwc3-msm`, `sched-walt`, `msm_geni_serial`, ...). Vanno sostituiti in blocco con quelli SM8150.
- bootconfig: `androidboot.hardware=android-desktop`, `androidboot.baseband=apq`.
- fstab: partizioni logiche EROFS in `super` con AVB; `persist`, `modem` (vfat), `dsp`, `bluetooth` montate in `/vendor/...`. Userdata ext4 con cifratura FBE.

**super** (`work/super/`): 12 GiB, A/B virtuale, tutte EROFS. `system_a` 1,0 GiB, `system_b` 4,1 GiB (system-other), `product_a` 1,8 GiB, `vendor_a` 368 MiB, `system_ext_a` 174 MiB, `vendor_dlkm_a` 16 MiB, `system_dlkm_a` 8 MiB. Il system ha fingerprint `Android/desktop_system/desktop`: è un **system generico** per tutti i Googlebook, non specifico di Dell.

**Istruzioni CPU** (`work/isa_ramdisk.txt`, 426 ELF dei ramdisk)
- MOPS solo in `__memmove_aarch64_mops` e `__memset_aarch64_mops`, MTE solo nell'allocatore scudo, SHA3/SHA512/SVE solo in `libcrypto`. Sono tutti percorsi scelti a runtime in base alla CPU.
- Nessuna istruzione oltre ARMv8.2 nel codice normale (niente LRCPC2/JSCVT/FCMA/I8MM diffusi). **Il rischio bloccante sembra escluso** per init, libc e linker.
- **Scansione completa** (`work/isa_full.txt`): 3.754 ELF arm64 tra system, vendor, product, system_ext, dlkm e 45 APEX. Solo **~40 file** contengono istruzioni oltre ARMv8.2, e ricadono in tre gruppi:
  1. **Percorsi SIMD scelti a runtime** in base alla CPU: `libjxl` (Highway), `libvpx`, `libcodec2_soft_av1enc`, `dav1d`, `libyuv`, BoringSSL (`libcrypto`), le librerie ML/camera/audio di Google desktop (probabilmente XNNPACK), bionic (`libc`, `linker64`: MOPS/MTE). Su A76/A55 usano la versione v8.2.
  2. **Dati dentro `.text` letti come codice**: per esempio `wpa_supplicant_mainline` ha 4.380 `retaa` concentrati in 2 sole "funzioni" e SVE dentro `__cfi_check`. Sono tabelle, non codice eseguito. Il binario è marcato `BTI, PAC` (le forme hint, che su A76 sono NOP).
  3. **Widevine** (`drm-service.widevine-rikers`): ha un po' di tutto (MTE, FCMA, CSSC, SM4, LRCPC2). Potrebbe crashare su nabu, ma Widevine L1 richiede comunque un TEE che non avremo: va disattivato o sostituito con ClearKey/L3.
- In nessun binario "normale" compaiono LRCPC2/JSCVT/FCMA in modo diffuso, quindi **system e vendor sono compilati per ARMv8 generico**. La conferma definitiva arriverà dal boot in QEMU con `-cpu cortex-a76` (fase 2).
- **ART è configurato per `dalvik.vm.isa.arm64.variant=cortex-a55`**, `features=default`. Il codice Java compilato sul dispositivo usa già il set di istruzioni dei core piccoli di nabu.

**Vendor di mica** (`work/fs/vendor`, `work/fs/vendor_dlkm`)
- `ro.board.platform=hamoa`, `ro.hardware.type=CLAMSHELL`, `ro.build.characteristics=desktop`, `ro.board.api_level=202604`.
- Stack Qualcomm downstream completo: GPU con `msm_kgsl.ko` e blob `vulkan.adreno.so` (firmware `gen70500_*`), display con `msm_drm.ko` (techpack), audio q6/SPF/LPASS, Wi-Fi `cnss2` + `qca_cld3_kiwi_v2`, Trusty per KeyMint/Gatekeeper, EC ChromeOS (`cros_ec_*`). Niente di questo è riutilizzabile su SM8150.
- Grafica: `ro.hardware.egl=angle` sopra `ro.hardware.vulkan=adreno`, `ro.hwui.use_vulkan=true`. È l'architettura ideale per noi: **basta sostituire il driver Vulkan con Turnip** (Mesa, supporta bene Adreno 640) e ANGLE fa il resto.
- Composer: `android.hardware.composer.hwc3-service.drm`, cioè **drm_hwcomposer generico su DRM/KMS**. Dovrebbe funzionare con il driver `drm/msm` upstream (DPU di SM8150).
- Gralloc: allocator QTI (`vendor.qti.hardware.display.allocator-service`). Da sostituire con minigbm (o gbm di Mesa).
- Quindi il vendor per nabu sarà un ibrido: **driver upstream del kernel + Mesa + HAL generici di Android/Cuttlefish**, invece dei blob Qualcomm.

## Punto di partenza

| | Valore |
|---|---|
| Immagine sorgente | `mica-user` (Dell XPS Googlebook, Snapdragon X Elite, ARM64) |
| Build attuale | `16693588_CL3B.260622.276.R5`, branch `arsp-26Q3-desktop-release`, 2026-11-06 |
| URL | https://dl.google.com/device/recovery/mica-user/16693588/recovery.zip |
| Dimensioni | zip 7,08 GiB (7.601.819.389 byte), immagine 17,9 GiB (19.230.966.272 byte) |
| MD5 (catalogo) | `47a9db285a6604653424f90af3943295` |
| Catalogo | https://dl.google.com/dl/edgedl/device/recovery/production_recovery.json |
| Base | Android 17, kernel GKI `android16-6.12` su ARM (arm64, pagine 4K, boot con device tree, niente ACPI) |
| Bootloader originale | depthcharge con boot image Android (boot / init_boot / vendor_boot) |
| super | 12 GiB, A/B virtuale, EROFS: system, system_ext, product, vendor, system_dlkm, vendor_dlkm |

Target: nabu = SM8150 (Snapdragon 860), CPU Kryo 485 (Cortex-A76 + A55, ARMv8.2), GPU Adreno 640, 6 GB RAM, UFS, display a doppio DSI.

## Progetti da cui copiare (non ufficiali)

- **gbos-x1p**: stesso obiettivo (ARM64 bare metal, ThinkBook Snapdragon X Plus). In QEMU arriva a `sys.boot_completed=1`; sull'hardware non ha ancora fatto il boot. Script utili: `tools/fetch_mica.py`, `tools/qemu_bench/`.
- **gbos-vm**: mica in QEMU su Mac. Ricostruisce `vendor` con pezzi di Cuttlefish (KeyMint/Gatekeeper software), Mesa per la grafica, regole SELinux mirate. La pipeline è in `build-image.sh`.
- **gbrunch**: port bare metal x86 (HP Intel). Ha la documentazione più dettagliata su layout GPT, super, AVB e KMI (`REPORT.md`) e tool come `check_kmi.py` e `verify_avb.py`.
- **OpenBook**: ricerca su layout, props e GMS (`docs/RESEARCH.md`).

## Fasi

### Fase 0: preparazione (nessun rischio)
- [ ] Cartella del progetto
- [ ] Backup delle partizioni critiche di nabu (`persist`, `modemst1/2`, `fsg`, `fsc`, `efs*`) se non è già stato fatto in UT-NABU
- [ ] Download della recovery `mica` e verifica MD5
- [ ] Strumenti: `qemu-system-aarch64`, `edk2-aarch64`, toolchain `aarch64-linux-gnu`, `erofs-utils`, `repo`

### Fase 1: analisi dell'immagine (sul PC)
- Tabella GPT, estrazione di `super` (`lpunpack`), `boot`/`init_boot`/`vendor_boot` (`unpack_bootimg`)
- Config del kernel, elenco dei moduli in `system_dlkm` / `vendor_dlkm` e del simbolo KMI
- Props, fstab, manifest VINTF, servizi HAL Qualcomm da sostituire
- **Controllo bloccante sulle istruzioni della CPU**: il build è ottimizzato per Oryon (ARMv8.7). Va verificato che system/ART non usino istruzioni che i Cortex-A76/A55 non hanno (props `dalvik.vm.isa.arm64.*`, librerie con varianti per CPU). Se ne usano, serve ricompilare o emulare le parti interessate, come fa gbos-x86 per i vecchi Intel.

### Fase 2: boot in QEMU con la CPU di nabu
- `qemu-system-aarch64 -M virt -cpu cortex-a76` (TCG, senza KVM: lento ma fedele)
- `vendor` ricostruito come in gbos-vm / gbos-x1p: KeyMint/Gatekeeper software di Cuttlefish, virtio-gpu + Mesa, HAL Dell assenti disattivati
- Obiettivo: `sys.boot_completed=1` con il set di istruzioni esatto del SM8150. Se fallisce qui, non ha senso toccare il tablet.

### Fase 3: kernel su nabu
- Kernel GKI 6.12 di Google preso da `boot` di mica (così i moduli firmati di `system_dlkm` restano validi)
- Moduli vendor SM8150 compilati contro il KMI `android16-6.12`: clock, pinctrl, regulator, UFS-qcom, msm DRM/DPU/DSI, pannello, touch, PMIC, USB
- DTB di nabu portato dal ramo mainline/community su 6.12
- Test con `fastboot boot` (non scrive nulla sul tablet). Log tramite pstore/ramoops o USB gadget
- Obiettivo: `adb shell` sul tablet

#### Fase 3, dettaglio (2026-11-27)
- **Sorgenti**: `work/src/ack` = kernel/common al commit esatto di mica `08dd7534bf440945cf2b5f83876eb22a42375adb` (android16-6.12, KMI generation 6). `work/src/nabu-6.14` = [atria0/linux-xiaomi-nabu](https://github.com/atria0/linux-xiaomi-nabu) `nabu/6.14.11` (base sm8150-mainline 6.14.11, già con bring-up Android 17), solo come riferimento.
- **Compilatore**: Clang **r536225** di Google, obbligatorio: `CONFIG_GENDWARFKSYMS=y` calcola i CRC dei simboli dalle info DWARF, quindi un compilatore diverso darebbe CRC diversi e moduli rifiutati.
- **Device tree**: `sm8150-xiaomi-nabu.dts` (1185 righe) dal ramo di atria0. Driver già nell'ACK 6.12: CS35L41, KTZ8866, FSA4480, regolatori PM8150/PM8150L, WCN3991 BT, rmtfs, ramoops. **Da portare** (5): pannello `xiaomi,nabu-csot-nt36523` (variante di `panel-novatek-nt36523.c`), touch `novatek,NVT-ts-spi` (`nt36523/nt36xxx.c`), caricatore `lionsemi,ln8000`, scheda audio `qcom,sm8150-sndcard` (`sound/soc/qcom/sm8150.c`), quirk `xiaomi,nabu` in `qcom_scm.c`.
- **Config**: `nabu_gki.fragment` sul modello di `db845c_gki.fragment` (board AOSP di riferimento SDM845), con gli equivalenti SM8150: `PINCTRL_SM8150`, `SM_GCC_8150`, `SM_GPUCC_8150`, `SM_VIDEOCC_8150`, `SM_DISPCC_8250` (copre SM8150), `INTERCONNECT_QCOM_SM8150`, UFS/QMP, `DRM_MSM`, `ATH10K_SNOC` (Wi-Fi WCN3990), QDSP6.
- **Primo obiettivo sul tablet**: `fastboot boot` (non scrive niente) con kernel GKI di Google + moduli nostri + DTB nabu → **adb via USB** (DWC3 e configfs sono già nel kernel GKI). Log tramite pstore/ramoops.

### Fase 4: Android/Googlebook sul tablet
- Dove mettere `super` (12 GiB): file immagine su userdata per i test, poi ripartizionamento come nelle guide dual boot di nabu
- Grafica: Turnip (Vulkan per Adreno 640) + ANGLE, gralloc minigbm per msm, composer DRM
- Touch, batteria, Wi-Fi, rotazione
- Obiettivo: desktop Googlebook sullo schermo del Pad 5

### Fase 5: hardware extra
Audio (ADSP/q6, il più difficile), penna, tastiera cover, fotocamere, sensori, sospensione.

## Rischi principali

| Rischio | Impatto | Quando lo scopriamo |
|---|---|---|
| Il codice usa istruzioni oltre ARMv8.2 | Bloccante o lavoro enorme | Fase 1-2 |
| Supporto SM8150 sul kernel 6.12 | Alto, ma il mainline copre bene sm8150 | Fase 3 |
| Grafica Adreno 640 su Android 17 | Medio: Turnip è maturo, l'integrazione con Android no | Fase 4 |
| Audio | Alto | Fase 5 |
| Spazio su UFS (super da 12 GiB + userdata) | Basso | Fase 4 |
| Niente OTA: ogni aggiornamento va riportato a mano | Fastidio continuo | Sempre |
| Immagine proprietaria di Google | Le build non si possono ridistribuire, solo gli script | Sempre |

### Prova pronta, non ancora flashata (2026-11-27 17:41)
Ipotesi (dagli appunti di UT): lo stack USB Qualcomm (`init.qcom.usb.rc` + HAL `usb-service.qti`) resetta il gadget dopo SELinux. Nel pre-init completo infatti il gadget veniva ri-enumerato e il log si interrompeva. In `work/nabu-android/` ci sono boot/vendor_boot/super costruiti con `GBOS_DEBUG_PREINIT=1` e lo stack USB Qualcomm disattivato (`GBOS_QCOM_USB=0`, default). Per provarli: avvia `python3 -I scripts/nabu/kmsg_listen.py` sul PC, tablet in fastboot, poi `fastboot flash boot_b work/nabu-android/boot.img`, `fastboot flash vendor_boot_b work/nabu-android/vendor_boot.img`, `fastboot flash super work/nabu-android/super.img`, `fastboot set_active b`, `fastboot reboot`. Log in `work/nabu-android/kmsg.log`; adb con `adb connect 172.16.42.1:5555`.

### 2026-11-27 sera: display acceso con Googlebook OS sul Pad 5
Risolti in ordine: (1) stack USB Qualcomm (`init.qcom.usb.rc` + HAL usb qti) sostituito da USB minimo AOSP in `gbos-nabu.rc` → adb via cavo (`ro.adb.secure=0` di debug); (2) **VINTF**: `bluetooth_audio.xml` di mica duplicava `android.hardware.bluetooth.audio` dell'APEX audio di Cuttlefish → manifest nullo e TUTTI i servizi vendor rifiutati; (3) **display**: l'attesa di 20 s nel pre-init faceva scadere il `deferred_probe_timeout` prima di `gpucc_sm8150` → GPU senza IOMMU → bind DRM fallito; tolta l'attesa e `deferred_probe_timeout=120` + `log_buf_len=8M`. Risultato: `[drm] Initialized msm`, SurfaceFlinger su 1600x2560@120, schermo acceso (blu, due metà dual-DSI), framework a `pms_ready`. Log kernel leggibile con `ro.logd.kernel=true` → `adb shell logcat -b kernel -d`.
