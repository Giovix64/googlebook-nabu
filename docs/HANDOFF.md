# Handoff — Googlebook OS su Xiaomi Pad 5 (nabu)

Stato aggiornato al **3 dicembre 2026, sera**. Questo file è il punto di partenza per riprendere il lavoro.
Il diario tecnico delle sessioni precedenti è in `docs/HANDOFF-storia.md`. Le sezioni §1 e §2 qui sotto
contengono anche stato e passi storici: per ripartire usare questa nota, non i vecchi comandi di pubblicazione.

## Ultimo stato — 0.5NT

- **ROM 0.5NT pronta in locale**, da base `release/googlebook-nabu-v0.4.39NT`. Cartella `release/googlebook-nabu-v0.5NT/`
  con `manifest.json` e `SHA256SUMS`; ZIP `release/googlebook-nabu-v0.5NT-part1.zip` (1,8 GB) e
  `release/googlebook-nabu-v0.5NT-part2.zip` (2,0 GB). Verificati SHA-256 delle immagini, integrità di entrambi gli ZIP,
  contenuto del manifest, proprietà versione `0.5NT` e firma del Device helper **2.5.2** (versionCode 42, stesso certificato).
  `boot.img` e `vendor_boot.img` identici alla base. Canale `NT` = `untested`. Nessun OTA o pubblicazione eseguiti
  in questa sessione. Il tablet è stato poi osservato con **0.5NT** avviata.
- **Build ripetibile:** `apps/penstatus/build.sh`, poi `scripts/release/patch_release.sh` con hook
  `scripts/release/hooks/v0.5.sh`, `PARTS="vendor system_ext product"`, `GBOS_DEVICE_HELPER_APK` al nuovo APK e
  `GBOS_REPACK_DIR` a una cartella di lavoro nuova. Questa build è in `work/build-0.5NT.CnUg3X3i/`; non ha toccato
  `work/repack` precedente. Non sovrascrivere la release o gli ZIP esistenti. Changelog: `## 0.5`.
- **Tablet visto prima su 0.4.39NT, poi su 0.5NT**, utente Android 10, SELinux globalmente enforcing. Termux:X11 aggiornato con APK ufficiale
  `work/linux/x11/termux-x11.apk` nell'utente 10: `pm path` punta a `/data/app`, non a `/system_ext`. Dopo la richiesta
  di avvio Galculator sono comparsi `gbos-x11`, Openbox e la finestra Termux:X11; non verificata la finestra di Galculator.
  La copia integrata aveva fallito il caricamento di `libXlorie.so`; il caso installazione pulita resta da provare.
- **Discover non diagnosticato fino in fondo:** sull'ultima prova non è rimasto in esecuzione; ADB non poteva leggere i
  log Debian. In 0.5NT, `scripts/linux/gbos-linux.sh` avvia D-Bus di sessione se disponibile e D-Bus di sistema se
  PackageKit è installato. L'avvio di `org.kde.discover` dal launcher salva l'errore in `$XDG_RUNTIME_DIR/discover.log`,
  leggibile dal Terminale Debian senza sudo. Provare separatamente: app X11 semplice, finestra Discover,
  catalogo AppStream e installazione con autorizzazione normale di polkit. Synaptic resta disponibile.
  Non avviare Discover come root, non allargare le regole polkit, non cancellare lock APT.
- **Audio Linux in 0.5NT:** PulseAudio come `droid` → FIFO privata → socket Unix con verifica degli UID su entrambi
  i lati → mixer Android (`LinuxAudio.java`, dal servizio Device helper). Niente microfono, TCP o accesso diretto
  alla scheda audio. Debian già installata: installare `dbus pulseaudio libasound2-plugins` con APT e riavviare
  Debian, senza reinstallarla. `scripts/linux/test-audio-relay.py` passato sul PC: PCM, UID errato, lettore bloccato
  e riconnessione. Non ancora provati sul tablet né il passaggio nel mixer né l'uscita udibile.
- **Prossima prova su 0.5NT:** verificare Terminale e app X11, raccogliere il log Discover, poi provare l'audio
  prima con PCM di silenzio (mixer, stop/riavvio) e solo dopo con suono quando consentito. Non presentare Discover o
  audio come funzionanti sul tablet prima di queste prove.

## Flatpak e Flathub — bloccati su 0.5NT

- Il Pad 5 su `0.5NT` (slot `_b` al controllo) usa il GKI Google `6.12.81-android16-6-g2bc1fb49dca3-ab16594713-4k`.
  Config verificata sul tablet e in `boot.img`: `CONFIG_USER_NS` e `CONFIG_PID_NS` assenti; niente `IPC_NS`.
  Anche con queste opzioni attive, il `chroot` attuale da solo non permette i namespace utente di Bubblewrap.
- `scripts/kernel/build_modules.sh` compila moduli e DTB nabu, ma la ROM avvia il binario Google `work/kernel/Image`
  (`scripts/nabu/build_nabu.sh`). Commit Google esatto `2bc1fb49dca33ce65e6cf7f3036165999d31feee` ora disponibile
  in `work/flatpak-kernel-test/ack`. `scripts/kernel/flatpak-test.fragment` abilita i namespace richiesti; `olddefconfig`
  li conferma, ma con gli strumenti locali elimina Rust Binder (caricato sul tablet) e ASHMEM. Non impacchettare
  questa configurazione: riprodurre prima la build GKI con Rust Android `1.82.0.p2`, bindgen e strumenti Kleaf,
  mantenendo protezione delle firme e SELinux. Verificare poi compatibilità dei moduli con `check_crc.py` e firme.
- Il Terminale Debian gira in `vendor_qti_init_shell`, dominio permissivo nella policy di `0.5NT` anche se SELinux
  è globalmente enforcing. Non abilitare i namespace utente nel kernel condiviso senza aver verificato che l'accesso
  al nuovo meccanismo resti limitato. Prima serve un ambiente di prova confinato e separato dall'avvio Debian esistente.
- **Prova isolata su PC:** `sh scripts/linux/check-flatpak-sandbox.sh` passa su Linux x86-64 con Bubblewrap non setuid.
  Crea un processo isolato, senza rete o dati dell'utente; non installa nulla. Non sostituisce una prova Debian ARM64
  sul tablet. **Nessuna immagine di prova prodotta e nessun Flatpak o Flathub installato sul tablet.** Niente Bubblewrap setuid,
  Flatpak root o sandbox disabilitata. Riprendere dalla prova di Bubblewrap come `droid` in una radice di montaggio privata;
  aggiungere Flathub ufficiale con verifica firme, solo per `droid`, dopo che la sandbox avvia un'app ARM64.

---

## 0. Come lavorare con Gio (leggere per primo)

- **Rispondere in italiano**, semplice e diretto. Gio vede il lavoro dal tablet e dal PC; non vede i log.
- **I flash (`fastboot`) e le pubblicazioni (`scripts/update/publish.sh`) li fa Gio.** Preparare build e OTA e dargli
  i comandi esatti, uno per blocco. `publish.sh` chiede la passphrase SSH (ssh-agent in fish).
- **Mai scrivere password, PIN o credenziali** al posto suo (anche Wi-Fi). Mai riusarle o ripeterle.
- **Chiavi e segreti solo in `~/.config/googlebook-nabu/`** (update_key.pem, ota_key.pem, apk.keystore,
  storagebox.conf, storagebox-read.conf). Mai nel repository, mai stamparne il contenuto.
- **Niente prove audio udibili** se Gio dice di essere fuori casa/in università (si possono riprodurre file di
  silenzio per le prove tecniche).
- **Ogni modifica al kernel o al display va provata sul tablet** (vendor_boot di prova flashata da Gio) prima di
  pubblicarla. Le prove che possono riavviare il tablet vanno annunciate.
- **Interfaccia del Device helper sempre curata e coerente** (stile Google scuro, schede arrotondate, pill, font
  google-sans), mai dialoghi Android di default.
- Gio scrive spesso "quanto manca?": rispondere con lo stato reale (cosa è fatto, cosa resta, stima).
- Il microfono non va mai in release incompleto; 120 Hz resta predefinito.
- Commit/push nel repository solo se Gio lo chiede (vedi §7: **nel repo principale non è committato nulla dal 29/11**).

---

## 1. Stato delle versioni

| Canale (server) | Versione | Note |
|---|---|---|
| Stable (`channels/stable.json` + `latest.json`, letto dalle app vecchie) | **0.4.22** | stabile attuale |
| Experimental (`channels/experimental.json`) | 0.4.22 | |
| Not tested (`channels/untested.json`) | **0.4.36NT** | pubblicata il 01/12 alle 18:27 |

Versioni costruite localmente (`release/`):
- **0.4.37NT — PUBBLICATA** (canale Not tested, 01/12 19:40).
- **0.4.38NT** — Terminale Linux (hook `v0.4.38.sh`, base 0.4.37NT, senza VB_DROP: la vendor_boot della base ha già
  i moduli). Prima della pubblicazione va pubblicato anche l'archivio Debian (§4 Terminale Linux).
- 0.4.35 (stabile) costruita ma **superata, da NON pubblicare**: contiene il bug del riavvio al cambio fotocamera.
- 0.4.36NT, 0.4.35NT, 0.4.33NT, 0.4.32NT, 0.4.31NT, 0.4.25, 0.4.22, 0.4.21, 0.4.17: tenute per gli incrementali.

### Cosa c'è nelle ultime versioni
- **0.4.35(NT)**: causa vera dei riavvii allo schermo corretta (dispcc sempre attivo, voto MMCX, GDSC MDSS in
  software — patch 0065), Light standby predefinito, altoparlanti, setup nuovo, canali di aggiornamento, OTA con
  Windows/Linux in dual boot (gbos-slot), log del kernel a ogni avvio.
- **0.4.36NT**: riavvio al cambio fotocamera corretto (usb_f_uvcb + libcamera), autofocus posteriore, foto migliori
  (esposizione 33 ms, guadagno digitale 1x, contrasto/saturazione/bilanciamento), log del kernel numerati, app 2.4.3.
- **0.4.37NT**: microfono funzionante (patch 0066 + catena MIUI + policy audio senza FM Tuner), correzione audio
  0059 di nuovo dentro, UFS 4.0 (patch 0067, rate A solo per memorie UFS ≥ 4.0), controllo del microfono in
  Settings for tablet, app 2.4.4.

### Il tablet di Gio adesso
- Slot attivo **_b**, sistema 0.4.35NT/0.4.36NT, con **vendor_boot di prova** flashata
  (`work/audio-fix/vendor_boot-0.4.36NT-prova-ufs-audio.img`: moduli q6 microfono + UFS con soglia di prova 0x300 +
  0059). Funziona tutto (UFS in rate A sulla sua UFS 3.1, ~1250 MB/s, nessun errore).
- Installando la 0.4.37NT via OTA tutto torna alla configurazione definitiva (soglia UFS 0x400 → la sua memoria
  torna in rate B).
- Memoria: Kioxia KLUDG4UHDC UFS 3.1 (spec 0x0310). Utente Android desktop = **user 10** (`/data/media/10/...`).

---

## 2. Prossimi passi immediati

1. **Controllare la build 0.4.37NT**: `tail work/build-0.4.37NT.log` (deve finire con gli zip
   `release/googlebook-nabu-v0.4.37NT-part1/2.zip`) e `work/publish-dry-0.4.37NT.log` (canale `untested`,
   `firma ok`, incrementali in `work/ota/0.4.37NT/from-*`). Se il dry-run non è partito o è fallito, rilanciarlo:
   ```
   FROM="release/googlebook-nabu-v0.4.36NT release/googlebook-nabu-v0.4.35NT release/googlebook-nabu-v0.4.25 release/googlebook-nabu-v0.4.22" DRY_RUN=1 bash scripts/update/publish.sh release/googlebook-nabu-v0.4.37NT 0.4.37NT "Microphone, sound fix, UFS 4.0 storage"
   ```
2. **Gio pubblica** (stesso comando senza `DRY_RUN=1`; con Wi-Fi lento `ONLY_INC=1` davanti, poi di nuovo senza).
3. **Prova sul tablet via OTA** (canale Not tested): microfono nel Registratore, altoparlanti, cambio fotocamera,
   Settings for tablet > Microphone > Check, `cat /sys/module/ufs_qcom/parameters/rate_a_min_spec` = 1024.
4. **Promozione a stabile** quando provata: build `0.4.37` dalla `0.4.37NT` con `scripts/release/hooks/version.sh`:
   ```
   GBOS_VER=0.4.37 PARTS="vendor system_ext product" bash scripts/release/patch_release.sh release/googlebook-nabu-v0.4.37NT googlebook-nabu-v0.4.37 scripts/release/hooks/version.sh
   FROM="release/googlebook-nabu-v0.4.37NT release/googlebook-nabu-v0.4.36NT release/googlebook-nabu-v0.4.25 release/googlebook-nabu-v0.4.22 release/googlebook-nabu-v0.4.17 release/googlebook-nabu-v0.4.21" bash scripts/update/publish.sh release/googlebook-nabu-v0.4.37 0.4.37 "…"
   ```
   (prima `DRY_RUN=1`). Il changelog dell'app parte dall'ultima stabile: per una stabile conviene consolidare in una
   sola sezione `## 0.4.37` tutte le voci dalla 0.4.22 (come fatto per la 0.4.35) e ricostruire l'app.
5. **Pulizia** dopo la stabile: release vecchie in `release/` (tenere ultima stabile, ultima NT, 0.4.22, 0.4.25 e
   quelle usate in FROM), zip `*-part*.zip` vecchi, `work/ota/<ver>` già sul server, `work/repack`, `work/ota/tmp`.
   Sul server tenere solo l'ultima versione pubblicata per canale (+ la precedente stabile). Cancellazioni definitive:
   chiedere conferma a Gio (il suo cestino era pieno: usava Shift+Canc).
6. **Utente con UFS 4.0** (512 GB, bloccato sul logo): chiedergli di provare la 0.4.37NT. Non provata su un tablet
   modificato (vedi §4).

---

## 3. Problemi aperti (in ordine di importanza)

1. **Microfono muto quando l'audio parte in ritardo.** In circa metà degli avvii il DSP audio parte (~17 s) ma non
   si presenta sul bus SLIMbus (manca "SLIM SAT: Rcvd master capability"): il servizio QMI slimbus dell'ADSP non
   compare e la scheda non arriva. Dopo 3 min `gbos-audio-route.sh` riavvia l'ADSP: la scheda arriva, gli
   altoparlanti vanno, **ma il WCD934x non riapre le porte di cattura** (durante l'SSR regmap-irq prova a scrivere sul
   bus spento — "Failed to write config 461.." —, poi AFE_PORT_START di SLIMBUS_0_TX risponde errore 9). Ripiego
   in 0.4.37: `debug.gbos.mic=ok|restart`, Settings for tablet > Microphone > Check > "Restart now"
   (`files/ota/reboot_now`, gbos-ota). Strade: (a) capire perché il DSP a volte non si presenta (confrontare log
   avvio buono/tardivo, servizio QMI 0x301 slimbus, pd-mapper/tqftpserv/rmtfs, tempi di gbos-dsp-start.sh); (b)
   aggiungere al driver WCD934x il ripristino dopo SSR. (a) è preferibile: toglierebbe anche i 3 min di attesa.
2. **Anteprima fotocamera girata di 90°** (e selfie salvati capovolti di 180°). Il provider webcam di Googlebook
   dichiara sempre orientamento 0 (nessun campo nel suo txtpb). Unica soluzione pulita: display orizzontale nativo
   `ro.surface_flinger.primary_display_orientation=ORIENTATION_90` (provato nella 0.4.18, allora sospettato dei
   riavvii che venivano dal display). Oggi la proprietà non è impostata: si può provare al volo da root con `setprop`
   + `stop; start` (si perde al riavvio). Va rivista anche la mappa della rotazione automatica (GBOS_SSC_MAP 3210),
   la boot animation e `user_rotation`.
3. **Fotocamera anteriore scura e bluastra al buio** (tuning ov8856 da rivedere).
4. **Riavvii in sospensione profonda** (s2idle): mitigati dal Light standby (wakelock `gbos_light_standby`).
   Da provare se spariscono con la correzione del display (0065) disattivando il Light standby; misurare la batteria.
5. **UFS 4.0** non provata su un tablet modificato. Se l'utente resta bloccato: chiedere un log (pstore/UART non
   disponibili; eventualmente vendor_boot di prova con `rate_a_min_spec=0x300` per forzare la rate A, o limitare a
   G3). Anche la GPT di una memoria da 512 GB potrebbe richiedere attenzione nell'installer.
6. Fotocamere disponibili solo qualche secondo dopo l'avvio (avviso "Camera starting").
7. Dual boot: dopo un aggiornamento WOA Helper / Dualboot Kernel Patcher vanno rifatti.
8. Piccoli: `gbos-ota` tratta un `--cancel` come download bloccato e ritenta (manca anche un pulsante Annulla);
   `publish.sh` non deduplica FROM con percorsi relativi/assoluti; ln8000_charger interroga l'I2C in sospensione;
   crash SLPI al risveglio; gracchio audio nel primo minuto (da riverificare con la 0059).
9. Vecchi (vedi storia): Wi-Fi 5 GHz utente spagnolo, barra di navigazione, Magisk, batteria a schermo spento,
   composizione GPU a 120 Hz, SELinux permissivo, OTG exFAT.

Problemi noti mostrati agli utenti: `docs/known-issues.json` (letto da `publish.sh`; `since`/`fixed` senza suffisso).

---

## 4. Scoperte tecniche importanti (non rifare le indagini)

### Display (riavvii allo schermo, risolto in 0.4.35, patch 0065)
MDSS_GDSC è sottodominio di MMCX senza voto proprio; dispcc chiamava `pm_runtime_put` dopo la probe → a schermo
spento MMCX a 0 → all'accensione "mdss_gdsc status stuck at 'off'" → SError/reset. Ora dispcc resta attivo (voto
low_svs) e il GDSC è in controllo software. Modulo `work/display-fix/0.4.35/dispcc-sm8250.ko` in vendor_boot.

### Fotocamera
- Catena: CAMSS + ov13b10 (posteriore, CSIPHY0 4 lane) / ov8856 (anteriore) + cn3927 (motore fuoco) → libcamera
  pipeline "simple" con ISP software (CPU) → `gbos-uvcd` → gadget UVC bulk (`usb_f_uvcb`, fork di f_uvc) su
  `dummy_hcd` → provider webcam USB di Googlebook (`internal_usb_camera_info.txtpb`: 2717:5a01 front, 5a02 back).
- **Riavvio al cambio fotocamera**: `usb_f_uvcb` — l'host smette di leggere senza avvisare, le richieste restano in
  dummy_hcd e si completano nello stream successivo mentre `req_free` viene ricreata senza lock → list_add corruption
  → panic. Correzione: allo stop `usb_ep_disable`+`usb_ep_enable` e attesa dei completamenti con `last_buf`
  (contatore `completing`). Sorgente in `scripts/camera/uvcb/`.
- **libcamera**: allo stop richieste in attesa di metadati IPA mai completate → ASSERT → gbos-uvcd moriva
  (`completeStalledRequests`). Diff completo: `patches/libcamera/0001-…patch` (anche FRAME_DURATION, Awb strength,
  helper sensori).
- **Qualità**: autofocus a contrasto in gbos-uvcd (Tenengrad 2x2, scansione 0..900 poi fine), ov13b10 guadagno
  digitale 2,5x→1x, `LIBCAMERA_SIMPLE_FRAME_DURATION_US=33333`, contrasto 1,4, saturazione 1,2, tuning
  (`scripts/camera/etc/simple/*.yaml`: blackLevel 4096, Awb strength 0.8, CCM identità).
- Gli indici delle fotocamere in libcamera cambiano a ogni avvio: scegliere per posizione (gbos-libcam `rear|front`).

### Audio / microfono (0.4.37)
- **Catena dei microfoni (da MIUI, `mixer_paths_overlay_static.xml` "handset-mic")**: ADC3→AMIC MUX5→ADC MUX5=AMIC→
  CDC_IF TX5 MUX=DEC5→AIF1_CAP Mixer SLIM TX5 e ADC1→…→DEC6→TX6; `MultiMedia1 Mixer SLIMBUS_0_TX`; ADC volume 16.
  **Sempre entrambe le porte**: con una sola, cambiando porte fra due catture, ADM_CMD_DEVICE_OPEN errore 2 e DSP
  rovinato fino al riavvio. In `gbos-audio-route.sh` (`mic_on`).
- **HAL audio** = HAL AIDL **di esempio** AOSP (`android.hardware.audio.service-aidl.example`), modulo configurato da
  `/vendor/etc/primary_audio_policy_configuration.xml`. "FM Tuner" e "Telephony Rx" sono flussi finti (rumore) e il
  Registratore li preferiva al microfono: tolti (`scripts/audio/etc/primary_audio_policy_configuration.xml`).
  L'HAL **ignora l'address** del microfono e apre sempre card 0 device 0 (stesso PCM degli altoparlanti).
- **q6asm-dai/q6routing mainline non reggono riproduzione+cattura sullo stesso frontend** (sessione ASM condivisa,
  chiusura routing per frontend, un solo port_id per sessione). Patch 0066: `capture_session_offset=1` (cattura
  del FE N sulla sessione N+1), mixer di cattura sulla sessione N+1, `q6routing_stream_close_session()`.
- Microfono muto dopo il riavvio dell'ADSP: vedi §3.1. **Non riavviare l'ADSP se serve il microfono.**
- Ordine DSP: il kernel prova ad accendere l'ADSP a ~4 s (fallisce, firmware non ancora disponibile);
  `gbos-dsp-start.sh` lo accende a ~17 s dopo rmtfs/tqftpserv.

### UFS 4.0 (0.4.37, patch 0067)
overcast302/linux decfa053 porta i Pad 5 con UFS 4.0 a HS-G4 **Rate-A**. Il nostro kernel 6.12 non legge
`limit-hs-gear`/`limit-gear-rate`; il PHY va programmato prima di conoscere la memoria: prima inizializzazione in
Rate-B al massimo G3, poi (memoria ≥ `rate_a_min_spec`, default 0x400) host_params passa a Rate-A e il quirk REINIT
riprogramma il PHY. Provato con soglia 0x300 sulla UFS 3.1 di Gio: G4 Rate-A, nessun errore.

### Aggiornamenti
- Canali firmati `channels/{stable,experimental,untested}.json` (+ `latest.json` = stable per le app ≤ 2.3.x),
  ordine NT < E < stabile, una versione nuova si propaga ai canali meno stabili se più vecchi. Incrementali automatici
  (anche all'indietro) da puntatori del server + ultime 5 di `work/published.log` + `FROM`.
- `gbos-slot`: GPT primaria autoritativa, ripara/ricostruisce la di riserva (posizione Xiaomi), gestisce le GPT
  spostate da Windows 24H2.

---

### Terminale Linux (0.4.38NT, in preparazione)
- Il Terminale Linux di Googlebook (AVF, `com.android.virtualization.terminal`) **non può funzionare**: il bootloader
  avvia il kernel in **EL1** ("CPU: All CPU(s) started at EL1", "HYP mode not available"), quindi niente KVM né VM.
- Soluzione: **Debian 13 arm64 in un contenitore (chroot)** sullo stesso kernel. `scripts/linux/gbos-linux.sh`
  (`install <tar.gz> | start | stop | remove | boot | run <cmd> | status`), installato in `/vendor/bin`, dati in
  `/data/gbos-linux/debian`. Utente `droid` (UID 5900, gruppi Android inet 3003, net_raw 3004, graphics 1003,
  media_rw 1023, sudo senza password = root del tablet), `/dev` minimo + `/dev/dri` (GPU), `/mnt/shared` =
  Download dell'utente Android, `resolv.conf` 644 con DNS pubblici, radice rimontata `suid` (/data è nosuid),
  `APT::Sandbox::User "root"` (l'utente _apt non apre socket).
- Terminale: `ttyd` 1.7.7 statico (non è in Debian 13; `work/linux/ttyd/`, SHA-256 verificato) su 127.0.0.1:7681
  con credenziali `droid:<token>` (nuovo a ogni avvio, `files/ota/linux_token`). App 2.5.0: `LinuxActivity`
  (icona "Terminal": scarica `linux/linux.json` firmato + archivio con SHA-256, `linux_cmd=install`, poi `start`,
  WebView), scheda in Settings for tablet (Open/Stop/Remove), setup "Set up Linux" lo avvia a fine setup.
  `gbos-ota` esegue `linux_cmd` e all'avvio chiama `gbos-linux.sh boot`.
- Archivio: `work/linux/debian-trixie-arm64.tar.gz` (rootfs LXC images.linuxcontainers.org 20261201 + ttyd),
  pubblicato da Gio con `scripts/linux/publish-linux.sh work/linux/debian-trixie-arm64.tar.gz "Debian 13 (trixie)"`
  (prima `DRY_RUN=1`). Provato sul tablet di Gio (installato a mano): terminale, rete, sudo, GPU visibile.

### App grafiche Linux (0.4.38NT, provate sul tablet di Gio il 2/12/2026)
- **Server X**: Termux:X11 (GPL-3.0, app `com.termux.x11`, da installare a parte: kit sotto). Il server
  (`com.termux.x11.CmdEntryPoint`) gira con `app_process` DENTRO il processo del Device helper (`X11Server.java`,
  CLASSPATH = APK di Termux:X11, `TMPDIR` = files/x11, `XKB_CONFIG_ROOT` = files esterni x11/xkb copiati da Debian).
  Socket astratto `@/data/user/<u>/com.gbos.devicehelper/files/x11/.X11-unix/X0`, esposto in Debian da socat
  (`/tmp/.X11-unix/X0`). Se il Device helper viene reinstallato il server muore: `LinuxApps.Launcher` lo riavvia e
  riapre Termux:X11 con CLEAR_TASK (altrimenti mostra l'ultima immagine).
- **GPU**: zink su Turnip (`MESA_LOADER_DRIVER_OVERRIDE=zink`, `MESA_VK_WSI_DEBUG=sw` in /etc/profile.d/gbos-display.sh).
  DRI3 di Termux:X11 si blocca con i buffer msm; VirtualGL impossibile (kernel GKI senza SysV shm).
- **Finestre**: openbox (`/etc/gbos/openbox-rc.xml` generato da gbos-linux `display` dal rc.xml di Debian: finestre
  normali ingrandite, 1 scrivania), riprova per 60 s finché il server X risponde, segue i cambi di dimensione.
  matchbox scartato (non prende le finestre già aperte, muore al cambio risoluzione).
- **Termux:X11, preferenze** (broadcast `com.termux.x11.CHANGE_PREFERENCE` da gbos-linux `display`): niente barra
  tasti extra, `displayResolutionMode scaled` + `displayScale 150` (divide la risoluzione: 1,5x come la densità di
  Android), `touchMode 3` (tocco diretto), Indietro/3 dita in su = tastiera Android.
- **Pulsante tastiera**: `LinuxKeyboard.java`, servizio di accessibilità del Device helper (acceso con
  WRITE_SECURE_SETTINGS al primo avvio di un'app Linux), pulsante rotondo trascinabile solo sopra Termux:X11, tocco =
  GLOBAL_ACTION_BACK (Termux:X11 apre/chiude la tastiera). Gio: funziona.
- **Launcher**: 24 posti `LinuxApp01..24` (activity-alias spenti, `res/values/linux_apps.xml` + `linux_icon_NN.xml`
  generati, `<overlayable name="LinuxApps">`). `LinuxApps.publish()` crea overlay globali (FabricatedOverlay, Builder
  nascosti via reflection: proprietario = app) con nome (`string/linux_app_NN`) e icona (`drawable/linux_fg_NN`), li
  abilita e accende i posti. Lezioni (costate ore): nomi delle risorse con `com.gbos.penstatus:` (rename-manifest-
  package); overlay self-targeting = solo nel processo dell'app; idmap2d legge le icone SOLO da file `apk_data_file`
  (no file dell'app, FUSE, memfd, né fd aperti da root/`cmd overlay`) -> gbos-linux copia le icone in
  `/data/gbos-linux/icons` con `chcon u:object_r:apk_data_file:s0`. Serve **CHANGE_OVERLAY_PACKAGES** (privilegiato):
  aggiunto a `privapp-permissions-gbos.xml` dal hook v0.4.38 (system_ext). ATTENZIONE: con `enforce` un'app che
  chiede un permesso privilegiato non in allowlist blocca l'avvio. Sul tablet di Gio (0.4.32NT) è installata una
  build SENZA il permesso (overlay già creati restano); l'APK in `apps/penstatus/GbosPenStatus.apk` lo ha.
- **Catalogo**: `gbos-catalog.sh` (in /vendor/bin, copiato in Debian) -> `files/linux/catalog` (apps.tsv + icone
  192 px con rsvg-convert). Rifatto da `gbos-linux apps` all'installazione, all'avvio se manca, e dopo ogni apt
  (`DPkg::Post-Invoke` tocca `/var/lib/gbos/catalog-dirty`, gbos-ota lo vede e lancia `apps`), poi broadcast a
  `LinuxApps$Changed`. Provato: `apt install galculator` -> icona nel launcher in ~20 s. `gbos-linux app <id>` avvia
  l'Exec del .desktop come droid; gbos-ota accetta `linux_cmd=app:<id>` (id validato).
- `first_setup` installa anche openbox, mesa-vulkan-drivers, libgl1-mesa-dri, librsvg2-bin (serve rete).
- Test sul tablet senza OTA: script in /data/local/tmp (`gbos-linux.sh`, `gbos-catalog.sh`, `w.sh` = gestore
  provvisorio di linux_cmd al posto di gbos-ota, sparisce al riavvio).

### Kit di installazione Linux (per gli utenti)
- `release/googlebook-linux-kit/` (149 MB, ignorato da git): `install.html` (WebUSB, @yume-chan/adb 1.1.0 da esm.sh
  caricato solo a "Connect"; 6 lingue en/it/de/es/fr/pt automatiche + selettore; gli script del tablet rispondono
  `CODICE: testo inglese` (OK, ERROR_VERSION/APP/ARCHIVE/ROOT) e la pagina traduce il codice),
  `install.sh` (Linux/macOS), `install.bat` (Windows), `LEGGIMI.txt`, `files/` (termux-x11.apk, archivio Debian,
  `root.sh`, `launch.sh`, SHA256SUMS). Serve Googlebook OS **0.4.38NT+**. Flusso: installa Termux:X11, push
  dell'archivio in /data/local/tmp/gbos-linux-kit, `launch.sh` apre la shell root (`setprop debug.gbos.rootshell 1`,
  `nc 127.0.0.1 2323` con pause, provato a mano) che lancia `root.sh`: archivio in files/linux del Device helper
  dell'utente corrente, `linux_cmd=install`, apre Terminal. **Da collaudare** sul tablet con 0.4.38NT (tutti e tre;
  la pagina HTML non è mai stata provata con un tablet vero).

### Incidente 0.4.38NT (2/12/2026) e correzioni
- La 0.4.38NT pubblicata il 2/12 è un MISTO: `publish.sh` riusava i pacchetti già presenti in `work/ota/<ver>/`
  (payload completo e incrementali da 0.4.36NT/0.4.37NT del 1/12, da 0.4.22/0.4.25/0.4.32NT del dry-run delle 06:11)
  anche se la release era stata ricompilata; solo gli incrementali da 0.4.33NT/0.4.35NT erano della build nuova.
  Entrambe le varianti sono coerenti (la vecchia non chiede CHANGE_OVERLAY_PACKAGES, nessun blocco all'avvio), ma la
  vecchia non ha catalogo, icone, openbox. Corretto: `stale()` in publish.sh rigenera se la release (o quella di
  partenza) è più nuova del pacchetto. Da fare: pubblicare la build attuale come **0.4.39NT** (chi ha la 0.4.38NT non
  vede una ripubblicazione con lo stesso numero; la build vecchia non esiste più -> pacchetto completo).
- Mai due `publish.sh` insieme (work/ota/tmp condivisa: la 0.4.37 stabile è fallita per questo). Non modificare
  publish.sh mentre gira (bash lo legge a pezzi). La 0.4.37 stabile non risulta in work/published.log: ripubblicarla.
- DNS: le reti universitarie bloccano 1.1.1.1/8.8.8.8 e il Wi-Fi può non esserci all'avvio di Linux -> apt fermo.
  Ora `gbos-linux.sh dns` (riscrive resolv.conf con i DNS di `dumpsys connectivity` solo se cambiano) e gbos-ota lo
  chiama ogni 30 s mentre Linux è avviato (va nella prossima OTA).
- Tablet di Gio: 0.4.38NT nuova flashata con fastboot (slot b, dati tenuti), app completa reinstallata
  (CHANGE_OVERLAY_PACKAGES granted), pacchetti grafici + openboard + libreoffice installati a mano.

### Correzioni del 2/12 sera (da mettere nella 0.4.39NT, provate sul tablet con bind mount di gbos-linux.sh)
- **PATH**: gbos-ota (init) ha `PATH=/vendor/bin:/vendor/xbin`; gbos-linux ora esporta `/system/bin:...`. Prima
  mancavano `am` (launcher mai avvisato, preferenze Termux:X11 mai applicate), `dumpsys` (DNS Wi-Fi mai letti), e
  si usava un `mount` sbagliato. Nei miei test via tsh il PATH era quello di busybox: test sempre con
  `env -i PATH=/vendor/bin:/vendor/xbin /vendor/bin/gbos-linux.sh ...`.
- **mount di toybox**: niente `--bind` (usare `-o bind`) e niente bind di file di dispositivo (li tratta come
  immagini: losetup) -> /dev/null, zero, full, random, urandom, tty creati con `mknod -m 666` nel tmpfs.
  Prima erano file normali: `>/dev/null` falliva come droid -> app e openbox non partivano.
- **ponte socat** creato solo se manca (prima ogni app lo ricreava scollegando le altre); **openbox** in un ciclo
  continuo (`gbos-openbox-loop`), segue schermo intero/ridimensionamento.
- **base_ok**: setup completo solo se sudo, socat, xkb, openbox, rsvg-convert ci sono (senza rete apt "riusciva"
  lo stesso); `start` rifà il setup se mancano; apt con `DPkg::Lock::Timeout`; `write_dns` prima di apt.
- **SysV IPC emulato**: `scripts/linux/sysv-shim/gbos-sysv.c` (+ build.sh, clang NDK senza libc) -> LD_PRELOAD dal
  profilo (`/usr/local/lib/gbos/gbos-sysv.so`, copiato da /vendor/etc/gbos-linux/) e `QT_X11_NO_MITSHM=1`.
  OpenBoard (Qt 5, SingleApplication) ora parte e disegna. Hook v0.4.38 compila e installa la libreria.
- Build: `GBOS_VER=0.4.39NT PARTS="vendor system_ext product" bash scripts/release/patch_release.sh
  release/googlebook-nabu-v0.4.37NT googlebook-nabu-v0.4.39NT scripts/release/hooks/v0.4.38.sh`.

### 0.4.39NT (build pronta 2/12 18:14, da pubblicare) e stato dei canali
- Contiene tutto il lavoro Linux del 2/12 + setup/Bentornato con "Configura Linux" e "App store Linux" (Synaptic,
  `files/ota/linux_extra`, installato da gbos-linux dopo il setup; avviato con `sudo -E synaptic` da
  /usr/local/share/applications), barra di avanzamento nel Terminale + notifica Live Update (`LinuxProgress.java`,
  `files/ota/linux_progress` scritto da gbos-linux con APT::Status-Fd), stringhe del Terminale tradotte, app 2.5.1,
  tolto dai problemi noti il riavvio in deep sleep (non veritiero, Gio).
- Canali sul server (2/12 sera): stable = experimental = **0.4.22**, untested = 0.4.38NT (misto). La 0.4.37 stabile
  NON è stata pubblicata (le due pubblicazioni insieme): rilanciarla DOPO la 0.4.39NT, mai insieme.
- Sul tablet di Gio i fix girano con `mount -o bind /data/local/gl-new.sh /vendor/bin/gbos-linux.sh` (sparisce al
  riavvio): con la 0.4.39NT diventano definitivi.

### Ultimi fix nella 0.4.39NT (build 2/12 22:36, base `release/googlebook-nabu-v0.4.37` = ex 0.4.37NT rinominata da Gio)
- Ciclo infinito: `LinuxApps.publish()` in onResume del Terminale -> nuovi overlay -> Android riavvia le finestre
  dell'app -> onResume -> ... (tablet lento, Terminale nero). Ora publish solo se il catalogo cambia (firma in
  linux_slots "sig") e niente publish in onResume.
- Download doppio (setup + Terminale): un solo download per processo (AtomicBoolean), l'archivio vecchio si cancella
  prima del rename (su FUSE renameTo non sovrascrive -> "error:download rename").
- `start` doppio: due ttyd/token diversi -> l'app usava il token sbagliato (401) e ripartiva all'infinito. Ora lock
  `$R/.start-lock` (tolto da `boot`) e start_terminal chiude il ttyd vecchio.
- SuperTuxKart (finestra a dimensione fissa): regola openbox `class="supertuxkart"` a schermo intero.
- Per pubblicare: FROM con `release/googlebook-nabu-v0.4.38NT` e `release/googlebook-nabu-v0.4.37` (non più ...0.4.37NT).

- **Termux:X11 nella ROM** (dalla build 0.4.39NT delle 22:4x): `system_ext/app/TermuxX11/TermuxX11.apk` dal hook
  v0.4.38 (APK ufficiale 1.03.01, GPL-3.0, sorgente https://github.com/termux/termux-x11; librerie non compresse,
  extractNativeLibs=false -> basta l'APK). Prima chi non l'aveva installato vedeva "Termux:X11 is not installed".

### Prossimi passi Linux
- Ricompilare 0.4.38NT (app nuova + allowlist + gbos-linux/gbos-ota/gbos-catalog), poi Gio pubblica archivio
  (`scripts/linux/publish-linux.sh`) e OTA; collaudare il kit.
- Nascondere dal launcher Termux:X11 e il
  "Terminale" AVF di Google (non funziona sul Pad 5); audio (PulseAudio verso Android); Gio prova openboard.

## 5. Procedure

### Release
1. Modifiche in `scripts/…`, `apps/…`; changelog utente `docs/CHANGELOG-en.md` (sezioni `## x.y.z`, base senza
   suffisso: finisce nell'app). App: alzare `versionCode`/`versionName` in `apps/penstatus/AndroidManifest.xml`,
   `bash apps/penstatus/build.sh` (copia il changelog negli assets).
2. Hook `scripts/release/hooks/vX.Y.Z.sh` (copiare l'ultimo: v0.4.37.sh). Per promuovere senza modifiche:
   `scripts/release/hooks/version.sh` con `GBOS_VER`.
3. Build: `[VB_DROP="+lib/modules/x.ko=file …"] [VB_DTB=file.dtb] GBOS_VER=… PARTS="vendor system_ext product"
   bash scripts/release/patch_release.sh release/<base> googlebook-nabu-vX.Y.Z scripts/release/hooks/vX.Y.Z.sh`
   (~10-15 min; la versione dal suffisso: `E` experimental, `NT` not tested).
4. Dry-run: `FROM="…" DRY_RUN=1 bash scripts/update/publish.sh release/… X.Y.Z "note"`; poi Gio pubblica.
   Non lanciare due make_ota insieme (cartella tmp condivisa).

### Kernel e moduli
- Sorgente ACK `work/src/ack`, ramo **nabu** (patch esportate in `patches/kernel/0001…0067`; 0060-0064 annullate da
  commit di revert). Toolchain `work/toolchain/clang-r536225`, `work/toolchain/hostbin` (bc).
- Moduli: `export PATH=$PWD/work/toolchain/clang-r536225/bin:$PWD/work/toolchain/hostbin:$PATH; make -C work/src/ack
  O=$PWD/work/kernel-build ARCH=arm64 LLVM=1 LLVM_IAS=1 KBUILD_GENDWARFKSYMS_STABLE=1 -j$(nproc) modules`, poi
  `llvm-strip --strip-debug`. Modulo esterno uvcb: stessa riga con `M=$PWD/work/src/uvcb`.
- I moduli del primo stadio sono in vendor_boot (`lib/modules/*.ko`, in `<kver>/` sono link): si sostituiscono con
  VB_DROP. Moduli finali 0.4.37: `work/audio-fix/0.4.36/`.
- vendor_boot di prova a mano: script tipo `unpack_bootimg … --format=mkbootimg` + `vendor_boot_drop.py` + gzip +
  `mkbootimg` (vedi `patch_release.sh` righe 36-45). Gio la flasha su `vendor_boot_<slot attivo>`; ripristino con
  la vendor_boot della release corrispondente.
- libcamera: `scripts/camera/build_libcamera.sh` (build in `work/src/libcamera-build`, `ninja -C …`);
  gbos-uvcd/gbos-libcam: `aarch64-linux-android34-clang++ -std=c++17 -O2 -I… -lcamera -lcamera-base` (NDK r27c).
- Mesa/Turnip: `scripts/gpu/build_turnip.sh`, patch in `patches/mesa`.

### Accesso al tablet
- adb USB autorizzato. Shell di root solo quando serve: `adb shell setprop debug.gbos.rootshell 1`,
  `adb forward tcp:2323 tcp:2323`, `TSH_HOST=127.0.0.1 TSH_PORT=2323 python3 -I scripts/nabu/tsh.py '<cmd>' <timeout>`.
  Comandi lunghi o con molte virgolette: script in `/data/local/tmp` (tsh tronca o non esegue righe lunghe). Per
  processi che devono sopravvivere: `(setsid nohup sh script > log 2>&1 < /dev/null &)`. `setprop
  debug.gbos.rootshell 0` uccide i processi lanciati dalla shell di root.
- `/proc/asound` è leggibile solo da root; `grep -c "Xiaomi Pad 5" /proc/asound/cards` dà 2, non 1.
- La shell del tablet non ha `date +%N` (usare `/proc/uptime`); `/proc/asound/.../status` non esiste (procfs
  verbose spento).

### Strumenti di diagnosi
- `scripts/debug/gbos-kmsglog.sh` (servizio, log del kernel di ogni avvio in `/data/vendor/gbos-kmsg/`,
  `kmsg-NNNNN-…` dalla 0.4.36; prima la pulizia cancellava proprio i log più recenti), pstore a 0xa1600000.
- `scripts/debug/gbos-screencycle.sh [cicli] [etichetta]`: spegne/accende lo schermo a caso (prove dei riavvii).
- `scripts/audio/gbos-cap.c`: registrazione ALSA minima (env `GBOS_CAP_PREPARE/PERIOD/PERIODS/READ/FMT/NOSTART`);
  binario in `work/audio-fix/gbos-cap`. Analisi dei WAV con numpy (rms, zeri, spettro).
- `scripts/camera/gbos-libcam.cpp` (cattura da libcamera, `rear|front`, `GBOS_CONTRAST/SATURATION`),
  `scripts/camera/gbos-subdevctl.c` (controlli V4L2 dei sottodispositivi).
- Firmware MIUI originale (riferimento per audio/camera): `work/stock/vendor_a.img` (ext4, leggibile con `debugfs`).

### Cose da NON fare
- Non sostituire a caldo moduli audio/display (slim-qcom-ngd-ctrl, ktz8866, msm…): il tablet si riavvia.
- Non riavviare l'ADSP con la scheda audio attiva se serve il microfono; non staccare una porta del microfono fra
  due catture.
- Non provare driver Mesa con bind mount da /data (il linker li rifiuta).
- Crash ripetuti di SurfaceFlinger attivano il Rescue Party (riavvio in recovery).

---

## 6. Mappa del repository

- `apps/penstatus` — Device helper (`com.gbos.penstatus`): aggiornamenti e canali (`UpdateChecker`, `MainActivity`),
  setup (`SetupActivity`), Settings for tablet (`TabletSettingsActivity`: dimensione, cover, rotazione, luminosità,
  Power mode, Light standby, refresh rate, Microphone), servizio (`PenService`), tile. Comunica con `gbos-ota`
  tramite file in `…/files/ota/` (request, density, refresh, power_mode, light_standby, reboot, reboot_now…).
- `apps/fwoverlay`, `apps/wifioverlay` — overlay di framework (cover, Wi-Fi).
- `scripts/update` — `gbos-ota.sh` (servizio root: OTA, impostazioni, wakelock), `gbos-slot.c`, `make_ota.*`,
  `publish.sh`.
- `scripts/audio` — `gbos-audio-route.sh` (altoparlanti Cirrus + calibrazione, microfono, riavvio HAL), `etc/`.
- `scripts/camera` — gbos-camera.sh, gbos-uvcd.cpp, gbos-uvc-gadget.sh, uvcb/, etc/, build_libcamera.sh.
- `scripts/dsp`, `scripts/sensors` (gbos-ssc: rotazione e luminosità automatiche), `scripts/wifi`, `scripts/bt`,
  `scripts/pen`, `scripts/kernel`, `scripts/release` (patch_release, hook, vendor_boot_*), `scripts/debug`.
- `patches/kernel`, `patches/mesa`, `patches/libcamera`.
- `docs/CHANGELOG-en.md`, `docs/known-issues.json`, `docs/ROADMAP.md`, `docs/HANDOFF-storia.md`.
- `work/` (non nel repo): sorgenti (ack, libcamera, mesa, uvcb), build, toolchain, firmware stock, OTA, moduli.
- Server: Hetzner Storage Box, cartella `updates/` (scrittura via SSH porta 23 con chiave, lettura con sotto-account
  WebDAV in sola lettura); `latest.json(.sig)`, `channels/*.json(.sig)` firmati Ed25519, `<ver>/payload*.bin`,
  immagini per l'installer.

---

## 7. Da sapere prima di spostare il progetto

- **Repository principale: ultimo commit `c7f838b` (29/11)**; tutto il lavoro dal 30/11 (≈100 file: app, script,
  patch 0043-0067, hook, docs) è solo su disco. Prima di cambiare account conviene un commit (Gio decide).
- `work/src/ack` (ramo nabu) ha i suoi commit locali; le patch sono comunque esportate in `patches/kernel`.
- I segreti in `~/.config/googlebook-nabu/` non sono nel repo: vanno conservati/spostati a parte se cambia la macchina.
- Memorie di Claude (preferenze di Gio) in `~/.claude/projects/-home-gio-Android-googlebook-nabu/memory/`:
  le regole importanti sono comunque riportate al §0.

## Stato al 4/12/2026 sera (1.0 pubblicata, 1.0.1 pronta)

- **Pubblicate:** 1.0 stabile (OTA con incrementali da 0.4.37, 0.4.39NT, 0.99.9), modulo Linux
  `linux/debian-trixie-arm64-0.5.1-20261204.tar.gz`. GitHub: codice su `main`, release v1.0.1 (note + APK, niente
  immagini di Google: gli zip vanno su MEGA, link bit.ly/googlebookosnabufolder).
- **Da pubblicare (Gio):** 1.0.1NT poi 1.0.1 stabile (comandi: hook `scripts/release/hooks/v1.0.1.sh`,
  `FROM="release/googlebook-nabu-v1.0.1NT release/googlebook-nabu-v1.0 release/googlebook-nabu-v0.4.37"`).
- **Kernel:** kernel Flathub costruito da noi (`scripts/kernel/build_flathub_kernel.sh`, `flathub_release.sh`), moduli
  firmati con la nostra chiave; moduli fotocamera e `usb_f_uvcb` ricompilati (`build_flathub_uvcb.sh`).
- **Fotocamera:** HAL webcam patchata (orientamento 90, `scripts/camera/patch_usb_hal.py`).
- **Linux:** finestre separate (Xvfb senza MIT-SHM + gbos-wm + app com.gbos.linuxwindows), Flathub con bwrap via
  gbos-nsroot, app store installabile dopo il setup (`gbos-linux store`, `files/ota/linux_features`).
- **Device helper 2.6.2:** redesign Material 3 Expressive (`Ui.java`), scorciatoie penna (`PenButtons.java`: la penna
  manda Pagina giù/su via Bluetooth "Xiaomi Smart Pen Keyboard"), Cerchia e cerca via ContextualSearchManager
  (permesso privilegiato: funziona solo se lo chiede anche l'APK di sistema), trailer muto (`Trailer.java`,
  `/system_ext/media/gbos-trailer.mp4`, generato da `scripts/trailer/render.py`).
- **Batteria:** risvegli ridotti (gbos-ota senza fork, kmsglog, torch, wifi-btm, gbos-quiet.rc), percentuale reale
  (`vendor.cros_ec.display_soc.*`). Light standby ancora attivo: da provare senza.
- **Release tenute sul PC:** 0.4.37, 0.4.39NT, 1.0, 1.0.1, 1.0.1NT (basi degli incrementali). Il resto si rigenera.
- **Bluetooth a schermo spento (1.0.8NT, hook `v1.0.8.sh`):** il modulo Bluetooth del desktop (`AdapterSuspend`,
  APK BluetoothGoogle nell'apex com.android.bt) alla sospensione chiude tutti i collegamenti se
  `bluetooth.power.suspend.disconnect_acl.enabled` (predefinito vero) -> cuffie staccate, musica ferma. Ora `false`
  nella vendor build.prop; `hid_wake_up.enabled` di nuovo `true` (spento nella 0.4.17 per lo schermo che si
  riaccendeva: la causa era un'altra). Lette all'accensione del Bluetooth. Provato da Gio con setprop (5/12).
- **VPN e utente 0 (issue GitHub #9, 6/12):** GMS e Play Store girano anche nell'utente di sistema headless (0); una
  VPN dell'utente 10 non lo copre -> in Cina il controllo aggiornamenti di Play fallisce. Correzione in
  `gbos-ota.sh` (`vpn_user0`, ogni 5 s senza processi): quando compare un'interfaccia `tun[0-9]*`, `ndc network users
  add <rete VPN> 10000-19999` (app dell'utente 0; uid di sistema fuori). Provato a mano con WARP: dopo il comando
  `ip route get 1.1.1.1 uid 10226` -> `dev tun0` (prima wlan0), uid 1000 resta su wlan0. Parte automatica NON
  provata; va nella prossima build (vendor). Risposta all'issue preparata per Gio.
- **Linux fermo all'80% (issue GitHub, 6/12):** `inside()` usa `env -i`, che toglieva il `DEBIAN_FRONTEND` dei
  chiamanti -> debconf in dialog, `keyboard-configuration` aspettava per sempre. Ora `DEBIAN_FRONTEND=noninteractive`
  (+ `DEBCONF_NONINTERACTIVE_SEEN`) dentro `inside()`, preseed tastiera `us/pc105` e `dpkg --configure -a` prima di
  apt in first_setup. Verificato sul tablet con `gbos-linux.sh run`. Il terminale dell'utente non cambia (runuser -l).
- **Prossima build 1.0.9NT:** hook `v1.0.9.sh` (base `release/googlebook-nabu-v1.0.8`): fix VPN utente 0 + fix 80%,
  changelog `## 1.0.9` già scritto. Non ancora compilata.
- **Reinstalla Linux + log (1.0.9NT, 6/12):** gbos-linux `reinstall <archivio>` (rimozione + `install … keep-log`
  dallo stesso `files/linux/debian.tar.gz`), stato `removing`, registro per l'utente `files/ota/linux_log` (`ulog`,
  righe in inglese + una per pacchetto da APT Status-Fd, azzerato a ogni operazione). gbos-ota accetta
  `linux_cmd=reinstall`. Settings for tablet > Linux: Reinstalla (conferma), durante installazione/rimozione fase ·
  percentuale + barra + ultime 12 righe ogni secondo, pulsante Log a fine operazione; senza archivio: remove e poi
  LinuxActivity(auto_setup) riscarica (pref "linux"/"reinstall").
- **Batteria (proposta, NON in build):** `patches/proposals/qcom_smbx-typec-source-current.diff` + README con le misure
  (con cavo scadente peggiora: VBUS 4,2 V). Ci lavora un altro utente.
- **Carica rapida PPS (studio, NON in build, 6/12):** `patches/proposals/README-pps-charge-pump.md`: algoritmo Xiaomi
  (`work/xiaomi-nabu-kernel/`, sparse), valori DTS nabu e piano prudente (spento di base, limiti sotto Xiaomi).
- **Carica PD a 9 V (prova, NON in build, 6/12):** `patches/proposals/qcom_smbx-pd-9v.diff` (applicata in
  `work/kernel-flathub`, originale in scratchpad): contratto PD >= 8,5 V -> ICL 2 A, FCC 3 A (da 1,5/1,95), solo
  batteria 10-40 °C, ricontrollo 30 s. Prova: `work/test-hv9/vendor_boot-hv9.img` (base 1.0.10NT). Caricatore del PC
  di Gio: PDO fissi 5/9/12/15/20 V, niente PPS; Nintendo: 5 V 1,5 A e 15 V 2,6 A.
  **SICUREZZA (6/12):** con contratto PD fisso a 9 V l'LN8000 restava in SWITCHING (il driver lo accende a ogni
  inserimento) e caricava senza regolazione (~1,2 A a 4,31 V, PM8150B fermo): presente anche nella 1.0.10 pubblicata.
  Fix `patches/proposals/ln8000-no-auto-switching.diff` (pompa sempre in STANDBY finché non c'è il gestore PPS),
  inclusa in `work/test-hv9/vendor_boot-hv9.img` (seconda versione, 19:24).
  **USBIN_OV a 9 V:** il PM8150B andava in sovratensione (PAUSE) perché mancava USBIN_ADAPTER_ALLOW_OVERRIDE (0x1344) =
  FORCE_9V come in Xiaomi (smblib_set_usb_pd_allowed_voltage): aggiunto in qcom_smbx-pd-9v.diff. Prova 19:38 (terza
  immagine): caricatore PC 9 V, VBUS 8,6 V, ICL 2 A, batteria ~2,8 A a 92%, 29 °C, FV 4,40 rispettata.
  **1.0.11NT costruita (6/12):** hook `v1.0.11.sh`, base 1.0.10, moduli `work/charge-fix/1.0.11/` via VB_DROP. Da pubblicare.
  **Nella 1.0.12NT:** soglia temperatura del boost 9 V da 40/37 °C a 45/42 °C
  (come Xiaomi e JEITA: NABU_HV_TEMP_MAX/RESUME in qcom_smbx), più gradino opzionale sopra 50 °C a FCC 1 A.
- **gbos-ota (6/12, nella 1.0.12NT, hook v1.0.12.sh):** (1) l'OTA bloccava il ciclo principale per tutto il download: app
  Linux che non si aprono (linux_cmd non letto) e impostazioni ferme; ora apply() gira in background (ota_pid,
  request -> request.run). (2) vpn_user0() era finita DENTRO monitor(): mai definita nel ciclo, fix VPN #9 mai attivo
  in automatico (1.0.9-1.0.10); spostata fuori.
- **Livello batteria (analisi 6/12):** il nostro `qcom_fg` legge MSOC e lo scala come Xiaomi, ma NON carica il profilo
  batteria (Xiaomi: `fg-gen4-batterydata-nabu-sunwoda-8720mah.dtsi` + `qcom,fg-force-load-profile`), non ha charge_full
  (100% a carica finita), né cutoff/empty (3400/3100 mV). FV nostro 4,40 V, Xiaomi 4,45 (4,47 FFC). Log: 99% già a 4,25 V
  -> sospetto profilo predefinito nella SRAM del FG. Da verificare sul tablet (integrità profilo).
- **Profilo fuel gauge (6/12 sera, CONFERMATO e corretto a caldo):** dump SRAM in sola lettura (`work/fgdump/`,
  modulo `gbos_fgdump.ko`, DMA come fg-memif.c): integrità profilo (parola 299) = 0x00, capacità nominale (271) e
  attuale (287) = 3510 mAh -> il FG girava col profilo OTP generico, quindi il livello saliva ~2,5x troppo in fretta.
  Patch `patches/proposals/qcom_fg-nabu-profile.diff` (+ `qcom_fg_nabu_profile.h`, i 416 byte Xiaomi): accesso SRAM
  gen4 via DMA, caricamento come Xiaomi (RESTART_GO=0, profilo in parola 65, side-load SYS_CONFIG bit0, azzera
  FIRST_LOG_CURRENT 471, integrità HLOS_RESTART|PROFILE_LOAD, restart FG, NOM_CAP -> ACT_BATT_CAP 287), solo su
  `xiaomi,nabu`, parametro `gbos_fg_profile` (1), non riscrive se i primi 24 byte coincidono. Provato con
  rmmod/insmod (modulo `work/fg-profile/qcom_fg.ko`, nessun flash): caricato in ~10 s, capacità 8688 mAh, livello
  99% -> 87% a 4,30 V in carica; secondo insmod non ricarica. Il profilo resta nella SRAM finché la batteria resta
  collegata (anche col driver vecchio dopo un riavvio). NB: leggere tutto `/sys/kernel/debug/regmap/0-02/registers`
  tocca le finestre DMA senza permesso e lascia DMA_STS=0x04 (errore di log, il probe lo azzera).
  Da fare: vedere a che % si ferma a fine carica (FV 4,40 contro 4,45-4,48 del profilo) e decidere charge_full ->
  100%; cutoff/empty 3400/3100 mV (Xiaomi) da scrivere in SRAM; poi in build (VB_DROP qcom_fg.ko).
- **Luce notturna che lampeggia (6/12, corretto in gbos-ota.sh, per la prossima build):** drm_hwcomposer applica la
  matrice colore come CTM della CRTC (DSPP PCC); con i livelli che passano fra composizione GPU e overlay lo schermo
  alternava normale/filtrato. Prova: con `service call SurfaceFlinger 1008 i32 1` (tutto in GPU) non lampeggia più.
  `cm_check()` in gbos-ota: ogni ~2 s legge le impostazioni secure (night_display_activated, daltonizer, inversione,
  reduce_bright_colors) e con un filtro attivo spegne gli overlay; provato a caldo. Causa vera (kernel DPU o hwc) da
  capire più avanti. Anche: CPU info "unknown" = manca `ro.soc.model` (aggiungere SM8150 nella prossima build).
- **Gracchio altoparlanti (6/12, indagine):** alla prima riproduzione e a volte dopo un po'; pausa/play lo toglie;
  solo altoparlanti (non cuffie); YouTube ReVanced più spesso, YouTube di serie più a caso. Misure durante il
  gracchio: underrun 0, AudioFlinger timestamp disc=44 invariato (jitter ±80 ms presente ma non correlato), nessun
  messaggio cs35l41/q6/slimbus nel kernel. Ipotesi più probabile: disallineamento TDM/I2S AFE->CS35L41 all'avvio
  dello stream (clock/PLL non agganciato), che si riallinea con il riavvio dello stream. Prossimo passo: far
  riportare al driver lo stato PLL/errori dei CS35L41 all'avvio, eventualmente mute->unmute dopo l'aggancio; vedere
  insieme alla PR #1 di fikriazhr (CS35L41 mixer/DSP mode, in conflitto). Uscita speaker: 48 kHz, 4096 frame.
  Provati Soft Ramp 4 ms + Amp Gain ZC + DRE (spunto PR #1): aiuto scarso secondo Gio, tolti (tutti Off come di serie).
- **Aperti:** crepitio altoparlanti ad alto volume, Bluetooth raramente bloccato all'avvio, cuffie/audio BT non
  provati, Light standby, Cerchia e cerca da verificare sulla ROM.

---

## Root facoltativo con KernelSU Next (6/12 sera) — logica pronta, NIENTE build

> **REGOLA DA ORA IN POI (decisa da Gio, 6/12):** per OGNI nuova release si compila anche l'immagine root
> (`boot-root.img`, da quel boot.img con `scripts/root/make_boot_root.py`; `kernelsu.ko` ricompilato se cambia il kernel)
> e la si mette nel vendor (`/vendor/etc/gbos-root/boot-root.img`). L'updater (gbos-ota + Device helper), solo se
> l'utente ha scelto il root, deve usare quell'immagine: all'attivazione e in automatico dopo ogni OTA.
> Un boot-root vale solo per la sua versione (kernel e patch level): mai darlo per versioni diverse.
> Post Telegram con le istruzioni: `docs/telegram-root.md` (da pubblicare solo dopo la prova sul tablet).
> **Versione KernelSU Next = quella del manager ufficiale** (ora v3.4.2 = 33355, interfaccia 5): compilare modulo e ksuinit
> dal TAG della release (`work/src/ksun-342`, worktree di v3.4.2; repo `work/src/ksun` NON shallow, il numero di versione
> è 30000 + `git rev-list --count`). Col ramo principale (33760, interfaccia 6) il manager v3.4.2 dà l'errore rosso
> "manager troppo vecchio". ksuinit con il Rust di sistema (`PATH=/usr/bin:$PATH`, edition 2024), non rust-1.82.
> Se si passa a una nuova release di KernelSU Next: aggiornare anche `KSU_VERSION` in TabletSettingsActivity (link al
> manager) e il post. **Prova 6/12: boot-root (modulo del ramo principale) avviato da Gio con fastboot boot ->
> KernelSU-Next "In esecuzione, LKM (GKI2)", hook Tracepoint: il root funziona.** Immagine rifatta con v3.4.2
> (`work/root/boot-root-1.0.12NT.img`, 21:5x), da riprovare. Device helper 2.6.6 (51): riga "KernelSU Next Manager"
> con link alla release giusta; compilato, da installare (tablet scollegato).

Richiesta di Gio: opzione nell'updater per rootare il tablet; nella prossima build anche il fix della luce notturna
(cm_check) e il profilo della batteria (qcom_fg). Gio ha detto: preparare la logica, **non fare la build**.

**Come funziona (modalità LKM di KernelSU Next, nessun kernel nuovo):**
- `kernelsu.ko` non si carica con insmod/modules.load (usa simboli non esportati): lo carica `ksuinit` come `/init` del
  ramdisk di **boot** (non vendor_boot: il ramdisk generico di boot viene dopo quello di vendor e il suo /init vince).
- Catena in `boot-root.img`: `init` = ksuinit -> `init.real` = nostro pre-init (con `exec /init.google`) -> `init.google`
  = init di Google. Kernel, header v3 e patch level identici al boot.img della release.
- Script: `scripts/root/make_boot_root.py <boot.img> <ksuinit> <kernelsu.ko> <boot-root.img>`.
- Prova già fatta: `work/root/boot-root-1.0.12NT.img` (dal boot della 1.0.12NT; kernel uguale, ramdisk verificato).
  **NON ancora avviato sul tablet** (il riavvio in fastboot mi è stato bloccato dai permessi). Prova sicura, senza
  scrivere niente: `adb reboot bootloader` poi `fastboot boot work/root/boot-root-1.0.12NT.img`; verificare
  `adb shell ls /sys/module/kernelsu` e `dmesg | grep -i kernelsu`. Il riavvio successivo torna normale.

**Compilazione (già fatta, file in `work/root/`):**
- Sorgente `work/src/ksun` (KernelSU-Next, tag v3.4.2, commit b810f4c).
- `kernelsu.ko` contro il kernel che gira davvero (`work/kernel-flathub` + `work/kernel-flathub-out`, release
  `6.12.81-android16-6-g2bc1fb49dca3-ab16594713-4k`; NON `work/kernel-build`, che ha un'altra vermagic):
  `make -C work/kernel-flathub O=work/kernel-flathub-out ARCH=arm64 LLVM=1 LLVM_IAS=1 LOCALVERSION= M=work/src/ksun/kernel
  src=work/src/ksun/kernel CONFIG_KSU=m KBUILD_MODPOST_WARN=1 modules` (+ modules_install con INSTALL_MOD_STRIP=1),
  PATH con rust-1.82.0, clang-r536225, hostbin. I 10 simboli "undefined" sono attesi (li risolve ksuinit).
  Modulo non firmato: il kernel ha MODULE_SIG ma non FORCE.
- `ksuinit`: `cd work/src/ksun/userspace/ksuinit`, RUSTUP_TOOLCHAIN=stable, target aarch64-linux-android, linker NDK
  r27c `aarch64-linux-android26-clang`, RUSTFLAGS come nel workflow `ksuinit.yml` (crt-static + builtins).
- Il manager è l'app ufficiale KernelSU Next Manager (firma attesa compilata nel modulo): la installa l'utente.

**Updater (`scripts/update/gbos-ota.sh`, scritto, solo `sh -n`):**
- `RB=/vendor/etc/gbos-root/boot-root.img`, `RD=/data/gbos-root` (`enabled`, `boot-stock.img`).
- App -> `files/ota/root_cmd` = on | off; gbos-ota -> `root_status` = on | off | reboot | error | unavailable
  (unavailable = manca boot-root.img nel vendor: l'app nasconde l'opzione).
- on: salva il boot attuale in `boot-stock.img` e scrive `boot-root.img` su `boot<slot attuale>` (salta se uguale);
  off: riscrive `boot-stock.img`. Vale dal riavvio successivo.
- Dopo un OTA lo slot nuovo parte senza root: `root_boot_check` (una volta per avvio, a boot completato) con `enabled`
  e senza `/sys/module/kernelsu` rifà "on" col boot-root del vendor nuovo (stessa versione) -> root_status "reboot".
  Non riavvia da solo.
- Anche: `cm_check` ora rimanda il comando 1008 se SurfaceFlinger ha cambiato PID.

**Device helper 2.6.5 (versionCode 50, `TabletSettingsActivity.system()`): compilato e installato con adb sul tablet (6/12 21:40); il gruppo Root resta nascosto finché gbos-ota non scrive root_status (serve la build).** gruppo "Root" con interruttore
"Accesso root" (scrive root_want + root_cmd), testo sui rischi (banche, Wallet), "Riavvia ora" se root_status=reboot.
Da fare: changelog; mettere questo APK in system_ext nella build.

**Per la build (prossima, es. 1.0.13NT da 1.0.12NT) — da fare:**
1. Nell'hook, parte vendor: `install -m 755 scripts/update/gbos-ota.sh $D/bin/gbos-ota.sh` (porta cm_check + root);
   `mkdir -p $D/etc/gbos-root` e `python3 -I scripts/root/make_boot_root.py <boot.img della NUOVA release>
   work/root/ksuinit work/root/kernelsu.ko $D/etc/gbos-root/boot-root.img` (il boot della nuova release: se cambia
   kernel, ricompilare kernelsu.ko); controllare l'etichetta SELinux del file (vendor_configs_file va bene: lo legge
   gbos-ota, dominio permissivo).
2. Batteria: `VB_DROP="+lib/modules/qcom_fg.ko=work/fg-profile/qcom_fg.ko"` (profilo Xiaomi caricato, provato a caldo).
   Aperto: fine carica ancora da misurare (il log al 94% si è interrotto per il passaggio al PC) ->
   decidere charge_full -> 100% e cutoff/empty 3400/3100 mV.
3. APK Device helper nuovo in system_ext (come negli hook precedenti).
4. Prova: attivare root dall'app, riavvio, `/sys/module/kernelsu`, manager; disattivare; poi OTA con root attivo.

### Root: stato al 6/12 ~22:00 e prossimi passi
- **Il Device helper da solo non basta:** la sezione Root compare solo se gbos-ota scrive `root_status` (≠ unavailable),
  cioè con il `gbos-ota.sh` nuovo E `/vendor/etc/gbos-root/boot-root.img` nel vendor. Sulla 1.0.12NT installata non ci sono.
  Quindi al post Telegram NON va allegato l'APK: basta l'aggiornamento all'ultima NT (che lo contiene).
- **Sul tablet adesso:** Device helper 2.6.5 (installato con adb). Il 2.6.6 (link al manager) è compilato in
  `apps/penstatus/GbosPenStatus.apk` ma NON installato (tablet scollegato); Gio ha detto di installarlo solo se il root
  dall'app funziona già, e oggi non funziona (vedi sopra).
- **Prova senza build proposta (non fatta, attende Gio):**
  1. Gio prova l'immagine v3.4.2: `adb reboot bootloader && sleep 15 && fastboot boot work/root/boot-root-1.0.12NT.img`
     -> nel manager v3.4.2 non deve più esserci l'errore rosso "manager troppo vecchio".
  2. Poi, dalla shell di root di debug (`debug.gbos.rootshell`, tsh.py): overlay tmpfs con bind-mount del `gbos-ota.sh`
     nuovo su `/vendor/bin/gbos-ota.sh` e di `boot-root-1.0.12NT.img` su `/vendor/etc/gbos-root/boot-root.img` (creare il
     punto di mount nel tmpfs), riavviare il servizio `gbos_ota`, installare il Device helper 2.6.6.
  3. Interruttore Root dall'app -> scrive davvero `boot_a` (copia del boot originale in `/data/gbos-root/boot-stock.img`).
     Dopo il riavvio l'overlay sparisce (sezione di nuovo nascosta) ma il root resta; per toglierlo prima della build:
     `fastboot flash boot_a release/googlebook-nabu-v1.0.12NT/boot.img` (o il boot-stock salvato).
- **Poi la build** (vedi "Per la build" sopra) e solo dopo il post `docs/telegram-root.md`.

### Root: aggiornamento 6/12 sera (prove adb) + fix aperti sul Device helper
**Verificato sul tablet (root temporaneo via `fastboot boot`):**
- Avviando `work/root/boot-root-1.0.12NT.img` (modulo ramo principale 33760) KernelSU-Next risulta "In esecuzione,
  LKM (GKI2)", hook Tracepoint: il root si carica e funziona. Il manager v3.4.2 ufficiale però mostrava l'errore rosso
  "manager troppo vecchio" perché il modulo era di un'interfaccia più nuova.
- **Correzione fatta:** modulo + ksuinit ricompilati dal TAG v3.4.2 (worktree `work/src/ksun-342`; versione 33355 =
  manager ufficiale). `boot-root-1.0.12NT.img` rifatto con questi. **Questa immagine v3.4.2 NON è ancora stata avviata**:
  prima prova da fare `fastboot boot work/root/boot-root-1.0.12NT.img`, controllare che l'errore rosso sparisca.
- **`fastboot boot` è temporaneo:** al riavvio normale il tablet riparte SENZA root (modulo non caricato, niente `su`).
  Confermato: dopo un riavvio `su`/`resetprop` non esistono e `/sys/module/kernelsu` non c'è. Il permesso dato a "shell"
  nel manager vale solo a modulo caricato.

**resetprop / cambio ro.product.model (richiesta di Gio — test, NON per la promo):**
- Obiettivo: mettere `ro.product.model=XPS Googlebook` (valore vero di mica) al volo per vedere come reagiscono le app.
  È cosmetico: NON influisce sull'idoneità alla promo 5TB (quella usa la key attestation hardware, verificata lato server).
- `ro.*` è sola lettura -> serve `resetprop` (root). **Da verificare:** KernelSU Next in modalità LKM, da solo, potrebbe
  NON includere `resetprop`; probabilmente serve fornirlo (binario `resetprop`/busybox per aarch64, o un modulo KSU).
  Appena il root è su: `su -c "which resetprop"`; se manca, preparare il binario in `work/root/`.

**Fix aperti sul Device helper (penstatus), da fare:**
- **versionCode/Name:** on-disk siamo a 2.6.6 (51). Sul tablet è installato il 2.6.5 (50). Il 2.6.6 NON è ancora installato
  (Gio: installarlo solo quando il root dall'app funziona). Nella build la versione va riallineata (changelog incluso).
- **Sezione Root nascosta senza vendor nuovo:** `system()` mostra il gruppo Root solo se legge `root_status`. Finché non
  esce la build con `gbos-ota.sh` nuovo + `boot-root.img` nel vendor, la sezione non compare (atteso). Per provarla senza
  build: overlay come sopra.
- **Riga "KernelSU Next Manager":** apre la release GitHub di `KSU_VERSION` (ora v3.4.2) in TabletSettingsActivity.
  REGOLA: quando si aggiorna la versione di KernelSU Next, aggiornare `KSU_VERSION` nell'app (link) + il post Telegram
  + ricompilare modulo/ksuinit dallo stesso tag. Devono coincidere o il manager dà errore di versione.
- **Da controllare quando il root è attivo via app:** che `root_status` passi correttamente da off -> reboot -> on tra un
  riavvio e l'altro; che "Riavvia ora" compaia solo in stato reboot; che disattivando torni il boot-stock.

### 1.0.13NT costruita (6/12 ~22:45, NON pubblicata) — fix batteria + Luce notturna + root
- Comando: `VB_DROP="+lib/modules/qcom_fg.ko=work/fg-profile/qcom_fg.ko" GBOS_VER=1.0.13NT PARTS="vendor system_ext product"
  bash scripts/release/patch_release.sh release/googlebook-nabu-v1.0.12NT googlebook-nabu-v1.0.13NT
  scripts/release/hooks/v1.0.13.sh` (log `work/build-1.0.13NT.log`). Gio ha scelto di includere anche il root.
- Contenuto verificato: vendor_boot con `qcom_fg.ko` del profilo (md5 2174767…); vendor con `gbos-ota.sh` = repo
  (cm_check + root), `ro.soc.model=SM8150`, `/vendor/etc/gbos-root/boot-root.img` (vendor_configs_file) IDENTICO a
  `work/root/boot-root-1.0.12NT.img` (boot.img della 1.0.13NT = quello della 1.0.12NT); system_ext Device helper 2.6.6.
- Changelog `## 1.0.13` e known-issues `battery-level-fast`, `night-light-flicker` (fixed 1.0.13) aggiunti.
- **Prima di pubblicare / dopo l'installazione:** l'immagine root v3.4.2 non è ancora stata avviata: provare l'interruttore
  Root dall'app (riavvio, `/sys/module/kernelsu`, manager senza errore rosso), poi disattivarlo. Luce notturna: senza
  lampeggio dopo al massimo ~2 s. Batteria: livello coerente con la tensione.
- Pubblicazione (Gio): `FROM="release/googlebook-nabu-v1.0.12NT" bash scripts/update/publish.sh
  release/googlebook-nabu-v1.0.13NT 1.0.13NT "nota"`.
- Ancora aperto sulla batteria: charge_full -> 100% (il log `work/fg-profile/charge-full.log` si ferma al 94% perché il
  tablet è passato al PC, NON perché la carica fosse finita); cutoff/empty 3400/3100 mV.
- **PUBBLICATA da Gio alle 22:47 con la build delle 22:45** (quella è di nuovo in `release/`; la ricostruzione delle 23:00 con l'app corretta è in `work/rebuilt-1.0.13NT/`, NON usarla come base: non coincide col server). La correzione dell'app va nella 1.0.14NT. Dettagli della correzione: `inc_failed_for` (pacchetto completo al tentativo dopo)
  solo se l'errore è "The installation failed (...)"; con la rete che cade si ritenta l'incrementale (prima ogni errore,
  anche di rete, faceva scaricare i 2,9 GB). 
  APK 2.6.6 installato sul tablet con adb (23:0x). Pubblicazione con incrementali fino alla stabile:
  `FROM="release/googlebook-nabu-v1.0.12NT release/googlebook-nabu-v1.0.11NT release/googlebook-nabu-v1.0.10NT
  release/googlebook-nabu-v1.0.10" bash scripts/update/publish.sh release/googlebook-nabu-v1.0.13NT 1.0.13NT "..."`

### Incrementale 1.0.13NT fallito sul tablet di Gio (6/12 23:05)
- Errore `DownloadStateInitializationError`: hash sorgente di `vendor_boot_a` diverso. Il vendor_boot_a del tablet è
  stato modificato da KernelSU (ramdisk con `init`, `kernelsu.ko`, `ksu_config`: installazione diretta del manager,
  residuo delle prove root). boot_a è originale e KernelSU non è caricato. Rimedio: rimettere
  `release/googlebook-nabu-v1.0.12NT/vendor_boot.img` su vendor_boot_a, poi togliere `inc_failed_for` dalle prefs.
- **Bug trovato nel root della 1.0.13NT (corretto nel repo, va nella 1.0.14NT):** con root attivo boot_<slot> ≠ originale,
  quindi OGNI incrementale successivo falliva. Ora `apply()` rimette `boot-stock.img` prima dell'OTA e riapplica il root
  se l'OTA fallisce; dopo un OTA riuscito ci pensa `root_boot_check` sullo slot nuovo. NB: chi attiva il root sulla
  1.0.13NT e poi aggiorna alla 1.0.14NT avrà ancora il problema (il gbos-ota vecchio fa l'OTA): per quel passaggio
  disattivare il root prima di aggiornare, oppure tenere conto del pacchetto completo.
- Non usare "Installa" diretto dal manager KernelSU (modifica vendor_boot/boot e rompe gli incrementali).

### 1.0.14NT costruita (7/12 10:44, NON pubblicata)
- Base 1.0.13NT pubblicata; hook `scripts/release/hooks/v1.0.14.sh`; log `work/build-1.0.14NT.log`. Contenuto
  verificato: gbos-ota = repo (boot originale durante l'OTA con root, `root_was`), Device helper 2.6.7 (52) con
  l'incrementale che non passa al completo per errori di rete; boot, vendor_boot e boot-root.img invariati dalla 1.0.13NT.
- Piano di Gio: pubblicare come NT, poi se va bene promuoverla a stabile (version.sh, es. `GBOS_VER=1.0.14
  ... patch_release.sh release/googlebook-nabu-v1.0.14NT googlebook-nabu-v1.0.14 scripts/release/hooks/version.sh`).
- Build non pubblicate (rebuilt-1.0.13NT, old-1.0.14NT) cancellate il 7/12. 1.0.14NT rifatta alle ~11 con lAPK che contiene la sezione 1.0.14 del changelog (schermata novità: tutte le versioni dopo quella di partenza).

### 1.0.14 stabile costruita (7/12 ~11:20, NON pubblicata)
- Dalla 1.0.14NT pubblicata con `scripts/release/hooks/v1.0.14-stable.sh`: versione 1.0.14 + Device helper 2.6.8 (53):
  la schermata di benvenuto dopo un aggiornamento salva "seen" all'apertura (prima solo arrivando in fondo, quindi
  tornava a ogni riavvio se chiusa prima). Changelog `## 1.0.14` aggiornato. Non provato sul tablet (scollegato).

### Wi-Fi Direct / P2P (7/12 ~12:00) — FIX PROVATO A RUNTIME, DA METTERE NELLA PROSSIMA BUILD
- Sintomo (segnalato da un developer): "nearby devices"/app del telefono sul Googlebook non va; `dumpsys wifip2p` fermo
  in `P2pDisabledState`, log `Failed to setup interface for P2P`.
- Causa 1: Android chiede l'interfaccia `p2p0`, che con ath10k mainline non esiste. Il wifi HAL prende il nome da
  `wifi.direct.interface`: con `p2p-dev-wlan0` wpa_supplicant crea un wdev P2P-device su wlan0.
- Causa 2: mac80211 rifiuta la registrazione dei frame AUTH (0xb0, P2P2/PASN) sul P2P_DEVICE (-EINVAL, visto con kprobe
  su `cfg80211_mlme_register_mgmt`) e wpa_supplicant abbandona tutta l'interfaccia P2P. Patch:
  `patches/proposals/mac80211-p2p-device-auth.diff` (applicata in `work/kernel-flathub`, compilata con
  `build_flathub_kernel.sh modules`). Moduli provati: `work/p2p-fix/{mac80211,ath10k_core,ath10k_snoc}.ko` (ricaricati
  insieme a runtime: P2P in `InactiveState`, P2P-FIND ok, pagina Wi-Fi Direct col nome del dispositivo).
- **Per la prossima build:** vendor `build.prop` += `wifi.direct.interface=p2p-dev-wlan0`; vendor_boot con
  `VB_DROP="+lib/modules/mac80211.ko=work/p2p-fix/mac80211.ko +lib/modules/ath10k_core.ko=work/p2p-fix/ath10k_core.ko
  +lib/modules/ath10k_snoc.ko=work/p2p-fix/ath10k_snoc.ko"` (più il qcom_fg se la base non lo ha già). Nel ramdisk i file
  veri sono in `lib/modules/`, la cartella con la versione ha solo link. Changelog: "Wi-Fi Direct works (needed by
  nearby devices and phone apps on the tablet)".
- "Trasmettere le app" (com.google.ambient.streaming): richiede servizi cross-device attivi ANCHE sul tablet (non lo
  erano: ora il tablet compare come Googlebook nei gruppi). Lo Xiaomi 17 di Gio (Android 17, ROM cinese NexDroid) non
  mostra "Continua l'attività → App": limite lato telefono/Google, non del tablet. Da confermare con un Pixel su Android 17.
- Lezione build: un `make` del kernel senza RUSTC/PATH riscrive `.config` e toglie CONFIG_RUST; usare sempre
  `build_flathub_kernel.sh` (ripristino: copiare `kernel/config_data` in `.config`).

### 1.0.15NT costruita (8/12 01:25, NON pubblicata)
- Base 1.0.14 stabile pubblicata; hook `scripts/release/hooks/v1.0.15.sh`; log `work/build-1.0.15NT.log`; moduli in
  `work/1.0.15-mods/` (stessa compilazione; mac80211/ath10k identici, md5, a quelli provati a runtime per il P2P).
- Contenuto: Wi-Fi Direct (prop + mac80211), caricatori USB-A DCP a 2,2 A (`qcom_smbx.c`, NON provato su un tablet:
  un utente lamentava carica lenta, log a 5 V senza PD, ~1 A in batteria), Device helper 2.6.9 (54), changelog 1.0.15,
  known-issues `wifi-direct` e `usb-a-charging-slow` (fixed 1.0.15). boot.img identico alla 1.0.14.
- Per l'utente col caricatore lento c'è anche `work/dcp-fix/vendor_boot-1.0.14-dcp2.2A.img` (solo qcom_smbx sulla 1.0.14).
- Da provare quando il tablet torna: limite 2,2 A con caricatore USB-A (`limit_mA` nel charge log), Wi-Fi Direct dopo
  riavvio senza setprop.

### Audio che gracchia (segnalato da Gio 8/12) — DA INDAGARE
- In app Android (es. YouTube ReVanced) a volte l'audio gracchia; pausa e play rapidi lo sistemano. Ipotesi: lo stream
  q6asm/AFE parte con periodo/buffer o frequenza sbagliati (pausa/play rifà prepare: vedi backport q6asm-dai 6.14) o
  underrun all'avvio che non si riprende. Da raccogliere col tablet: quando succede (inizio riproduzione, dopo schermo
  spento, cambio app), `dumpsys media.audio_flinger` (frequenza, frame count, underrun) e dmesg q6asm/q6afe/cs35l41
  mentre gracchia e dopo pausa/play.
- 8/12 11:20, prima cattura (1.0.15NT, root attivo): gracchia dopo minuti di speaker inattivi (YouTube, app video;
  in Chrome più a caso). AudioFlinger pulito sia mentre gracchia sia dopo pausa/play: 48 kHz, frame 4096, underrun 0,
  nessun write ritardato, stessa traccia e stesso thread, NESSUN standby né riaccensione degli ampli con la pausa
  veloce (quindi il percorso HAL/q6asm/AFE non viene riaperto). dmesg muto durante il gracchio; all'avvio del video i 4
  cs35l41 ricaricano il DSP (Protection, CAL_STATUS 1). Ipotesi principale: stato del DSP di protezione degli speaker
  (cs35l41) dopo la riaccensione, che una pausa (silenzio) riporta a posto. File: `work/audio-crackle/` (af-crackle,
  af-ok, mix-ok = controlli DSP1 Protection a suono buono). Prossimo: alla prossima volta che gracchia rileggere gli
  stessi controlli (`tinymix -D 0 | grep -E 'DSP1 Protection|PCM Source'`) e confrontare; prova con cuffie/BT.
- 8/12 11:22, seconda cattura (gracchia ~25 s dopo uno standby dell'uscita): controlli DSP1 Protection dei 4 cs35l41
  IDENTICI a quelli col suono buono (cambiano solo heartbeat e temperatura): lo stato del DSP di protezione non spiega
  il gracchio. AudioFlinger ancora pulito (underrun 0; traccia nuova 77 col buffer pieno, latenza 256 ms). File
  `work/audio-crackle/mix-crackle.txt`, `af-crackle2.txt`. Prossimo: capire se il gracchio è già nei dati di Android
  (registrazione schermo con audio interno mentre gracchia: se la registrazione gracchia è sopra l'HAL) o sotto.
- Confronto col driver Xiaomi (techpack/audio/asoc/codecs/cs35l41, da soralis0912-dev/kernel_xiaomi_sm8150): DT degli
  ampli identico al nostro (boost 4 A/1 uH/15 uF, asp-sdout-hiz 3); Xiaomi carica tarature per uso (TL-music.txt,
  -voice, -voip, -misc: `cirrus,fast-switch`). Differenza grossa: Xiaomi NON iberna mai gli ampli (GLOBAL_EN a POST_PMU
  + mailbox CSPL RESUME, PAUSE allo spegnimento, DSP sempre avviato); il driver mainline (nostro e sm8150-mainline)
  dopo 3 s di inattività fa runtime suspend -> `cs35l41_enter_hibernate`, e alla ripresa exit_hibernate + regcache_sync
  + init_boost. Coincide con "gracchia dopo un po' che gli speaker sono fermi". Sul tablet: power/control=auto,
  autosuspend 3000 ms sui 4 ampli (2-0040..43). Prova a caldo: `echo on > /sys/bus/i2c/devices/2-004X/power/control`
  (niente ibernazione, come Xiaomi); se il gracchio sparisce, fix = niente autosuspend/ibernazione (DT o driver).
- 8/12 ~11:40: prova avviata sul tablet di Gio (power/control=on sui 4 ampli). Esito: GRACCHIA ANCORA -> l'ibernazione non c'entra; rimesso auto.

### 1.0.15 stabile costruita (8/12 12:32, NON pubblicata)
- Promozione della 1.0.15NT pubblicata (8/12 01:36) con `hooks/version.sh`, `GBOS_VER=1.0.15`; log `work/build-1.0.15.log`.
  boot e vendor_boot identici alla 1.0.15NT; vendor con wifi.direct.interface. Caricatore USB-A 2,2 A ancora non provato.
