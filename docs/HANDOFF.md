# Handoff — Googlebook OS su Xiaomi Pad 5 (nabu)

Stato aggiornato al **13 dicembre 2026, pomeriggio (14:00)**. Questo file è il punto di partenza per riprendere il lavoro.
Il diario tecnico delle sessioni precedenti è in `docs/HANDOFF-storia.md`. Le sezioni §1 e §2 qui sotto
contengono anche stato e passi storici: per ripartire usare questa nota, non i vecchi comandi di pubblicazione.

## Ultimo stato — 13/12: 1.0.19NT sul tablet, verso la 1.5 stabile con Miracast

- **Canali:** ultima stabile **1.0.16**. Sul tablet di Gio è installata la **1.0.19NT** (dettagli nella sezione
  "1.0.19NT (13/12)" in fondo). Comando di pubblicazione NT dato a Gio; non è confermato che l'abbia lanciato
  (controllare `channels/untested.json` sul server o chiedere):
  ```
  FROM="release/googlebook-nabu-v1.0.18NT release/googlebook-nabu-v1.0.17NT release/googlebook-nabu-v1.0.16 release/googlebook-nabu-v1.0.16NT release/googlebook-nabu-v1.0.15 release/googlebook-nabu-v1.0.15NT" DRY_RUN=1 bash scripts/update/publish.sh release/googlebook-nabu-v1.0.19NT 1.0.19NT "..."
  ```
- **1.0.19NT verificata dal vivo (13/12):** versione, `period_size_multiplier=4`, guadagni 847/18 sui 4 ampli, curve
  volume, fastrpc `gbos_quiesce=Y`/2500, 0 errori chan info, ADSP su con 0 riavvii, gbos_sensors/gbos_ssc/hexagonrpcd
  attivi, Device helper 2.6.12. Gio: crepitio sparito.
  **Manca la prova della sospensione**: col cavo USB attaccato il tablet non si sospende (suspend_stats success 0).
  Gio deve staccare il cavo, schermo spento ~10 min, poi controllare: kmsg "fastrpc: gbos: hexagonrpcd fermato",
  `/sys/power/suspend_stats`, niente "USER-PD DOG" a ripetizione né tempesta IRQ wcd934x, rotazione dopo lo standby.
- **1.5 stabile** = 1.0.19NT + Trasmissione schermo (Miracast, sezione in fondo). Decisione di Gio: 1.5 con
  Miracast ("al massimo ce lo ricompiliamo sopra"). Prima: prova di sospensione ok + prova Miracast con uno schermo
  vero. Poi:
  ```
  bash apps/cast/build.sh
  GBOS_VER=1.5 PARTS="vendor system_ext product" bash scripts/release/patch_release.sh release/googlebook-nabu-v1.0.19NT googlebook-nabu-v1.5 scripts/release/hooks/v1.5.sh
  FROM="release/googlebook-nabu-v1.0.19NT release/googlebook-nabu-v1.0.18NT release/googlebook-nabu-v1.0.17NT release/googlebook-nabu-v1.0.16 release/googlebook-nabu-v1.0.15" DRY_RUN=1 bash scripts/update/publish.sh release/googlebook-nabu-v1.5 1.5 "..."
  ```
  Ancora da fare per la 1.5: sezione `## 1.5` nel changelog (per una stabile consolidare le voci dalla 1.0.16:
  1.0.17–1.0.19 + Miracast), Device helper ricompilato con il changelog nuovo (versionCode 58) e installato
  dall'hook, known-issues (#14 Miracast).
- **Miracast, prova con la TV di Gio (Samsung LED40, 13/12 pomeriggio):** tre problemi trovati, corretti:
  1. TV invisibile senza elemento WFD (`wifi_display=1`): il gbos-ota.sh installato è vecchio, acceso a mano.
  2. Il gruppo Wi-Fi Direct finiva su **wlan0** (`p2p_no_group_iface=1` nell'overlay, pensato per chi ha `p2p0`):
     Android riconnetteva il Wi-Fi di casa sopra e la formazione falliva. Con `0` il gruppo va su `p2p-wlan0-0`
     (provato: collegato alla TV a 5180 MHz, IP 192.168.12.128, Wi-Fi di casa intatto). Messo in gbos-ota.sh
     (wfd_apply) e nell'hook v1.5 (overlay vendor). A caldo si perde quando il P2P si reinizializza.
  3. La TV (`User-Agent: SEC-WDH/UNVD`) risponde a M3 con il CSeq di M1: l'app ignorava la risposta, niente M4,
     dopo 15 s la TV chiudeva. Corretto in WfdSession (risposta con CSeq sconosciuto = richiesta più vecchia).
     Capacità della TV: CBP 3.1 e CHP 4.2, CEA 0x3f (fino a 1080p30), LPCM 44,1/48 kHz + AAC.
  4. Prova 13:56: la TV chiudeva subito dopo M2. Causa vera di 3 e 4: mandavamo M3 appena ricevuta la risposta a M1,
     prima di aver risposto all'M2 della TV. Ora M3 parte solo dopo M1+M2 (o 1 s dopo M1 se M2 non arriva).
  5. Prova 14:01: negoziazione RTSP completa M1–M7 (TV accetta 1280×720p30 CBP + AAC, SETUP client_port 19000, PLAY),
     poi l'encoder AVC rifiuta configure() (IllegalArgumentException: probabilmente CBP/livello 3.1 sul software
     c2.android.avc.encoder) e la chiusura mandava TEARDOWN dal thread principale = crash (NetworkOnMainThreadException).
     Ora: 4 configurazioni sempre più semplici con encoder nuovo ogni volta (log "video encoder ... step N"),
     WfdSession.stop() in un thread.
  6. **FUNZIONA (14:05, Gio):** immagine sulla TV. Restavano ritardo (margine PTS 200 -> 100 ms, KEY_LATENCY 1,
     buffer audio 100 ms; Gio non ha dato un giudizio dopo) e audio sia su tablet sia su TV: da app utente
     createAudioRecordSink rifiutato ("needs MODIFY_AUDIO_ROUTING") -> cattura semplice. Come app di sistema nella
     1.5 (privapp MODIFY_AUDIO_ROUTING) l'audio dovrebbe andare solo alla TV: **DA VERIFICARE sulla 1.5**.
  - La TV a volte non viene trovata: dopo un fallimento esce da Screen Mirroring; inoltre a caldo P2P_FLUSH +
    P2P_FIND da wpa_cli l'ha fatta ricomparire subito (script scratchpad p2preset.sh). Se succede spesso anche con
    la 1.5, far fare all'app un ciclo stopPeerDiscovery/discoverPeers più deciso.
- **1.5 COSTRUITA (13/12 14:13, exit 0, contenuto verificato: versione, overlay, gbos-ota.sh, GbosCast + privapp, DH 2.6.13; Gio pubblica con FROM 1.0.16 + NT 1.0.15–1.0.19):** log `work/build-1.5.log`, hook v1.5.sh (Cast + privapp + gbos-ota.sh +
  overlay p2p_no_group_iface=0 + Device helper 2.6.13), changelog `## 1.5`, known-issues `screen-cast` fixed 1.5. L'app scrive ogni messaggio
  RTSP nel logcat (`grep "GbosCast wfd"`). La TV dopo un fallimento esce da Screen Mirroring e smette di farsi
  trovare: va riaperta (Source → Screen Mirroring). Da sistemare: la scheda di sinistra dell'app viene tagliata in
  basso nella finestra non massimizzata; messaggio "Connection lost: …" non tradotto.
- **Miracast, prima del 13/12 pomeriggio:** app `apps/cast` (com.gbos.cast) scritta, compilata, protocollo verificato sul PC. Sul tablet di Gio è installata via adb
  come app utente (`adb install`), senza permessi privilegiati: prima di provare la 1.5 toglierla con
  `adb uninstall com.gbos.cast`, altrimenti la copia in /data copre quella di sistema. Il gbos-ota.sh sul tablet è
  quello vecchio (senza `wfd`): per provare prima della 1.5 l'elemento WFD va acceso a mano dalla shell root
  (`wpa_cli -p /data/vendor/wifi/wpa/sockets -i wlan0 WFD_SUBELEM_SET 0 000600101c440032` e `SET wifi_display 1`,
  dopo aver aperto l'app).
- **Penna, causa VERA (14/12 sera):** il file idc non bastava (21 ricollegamenti in 29 min, schermo acceso ogni volta).
  logcat: "Waking up ... reason=WAKE_REASON_WAKE_MOTION, details=android.policy:BLUETOOTH_DEVICE_CONNECTED": Android
  accende lo schermo a ogni collegamento HID Bluetooth (bluetooth.power.suspend.hid_wake_up.enabled=true dalla 1.0.8);
  la penna si ricollega 3-6 s dopo ogni spegnimento dello schermo. Fix: hid_wake_up=false (hook v1.5.1NT aggiornato,
  setprop già fatto sul tablet: vale dopo aver spento e riacceso il Bluetooth, fino al riavvio). La 1.5.1NT costruita
  alle 19:02 non lo aveva: RICOSTRUITA alle 19:23 col fix (verificata: hid_wake_up=false, idc, gbos-linux, DH 2.6.14, cs35l41). Gio ha rimesso la vendor_boot originale 1.5 (VPBR spento) e aggiornerà via OTA alla 1.5.1NT.
- **1.5.1NT COSTRUITA (14/12 19:02, exit 0, verificata):** da 1.5 con `hooks/v1.5.1NT.sh` (idc penna in vendor/usr/idc
  con etichetta vendor_idc_file, gbos-linux.sh offline, vendor_boot con cs35l41 VPBR 0076, Device helper 2.6.14 col
  changelog 1.5.1). boot.img uguale alla 1.5. Log `work/build-1.5.1NT.log`. Da pubblicare (Gio) sul canale untested con
  FROM=release/googlebook-nabu-v1.5. Zip Linux offline: `release/googlebook-linux-offline-20261214.zip` (da MEGA/GitHub).
- **14/12 sera (1.5 sul tablet di Gio), segnalazione Cuya (Telegram) + tablet scarico e caldo in custodia:**
  - Penna nella custodia (staccata, accesa): nel log dell'avvio precedente (`/data/vendor/gbos-kmsg/kmsg-00085-*`)
    150 ricollegamenti Bluetooth della penna e 154 accensioni dello schermo (~60 s ciascuna; poi ~123 s sveglio col
    wakelock `gbos_bt_link`). Correzione: `scripts/pen/idc/Vendor_1915_Product_4d81.idc` (`device.internal = 1`: la penna
    non accende più lo schermo). In prova sul tablet in `/data/system/devices/idc/` (vale al prossimo collegamento della
    penna; verificare con `dumpsys input` che risulti non esterna). Da mettere in vendor/usr/idc nel prossimo hook.
    Possibile seguito: non tenere il wakelock gbos_bt_link per la penna.
  - Spegnimento al volume massimo + distorsione "da cassetta" col tempo (Cuya, confermato da Gio): sui 4 ampli VPBR
    (protezione dal calo di tensione batteria) SPENTA: PWR_CTRL3=0x01000010 (bit 12 = VPBR_EN a 0), VPBR_CFG=0x02aa1905
    (valore di reset); Xiaomi mixer_paths: "VPBR Config" 33575688 = 0x02005308. Boost 4 A di picco x 4 ampli.
    Patch `patches/kernel/0076-...VPBR...` (solo su xiaomi,nabu, scritta in cache), moduli in `work/vpbr-fix/`
    (CRC verificati con lib e wm-adsp della 1.5), vendor_boot di prova `work/vpbr-fix/vendor_boot-1.5-vpbr.img`
    (1.5 + snd-soc-cs35l41.ko e -i2c.ko). DA PROVARE da Gio. Altre differenze con Xiaomi: Digital PCM Volume 817
    (noi 847 da Harshit, +3,75 dB), DRE on (noi off).
  - Download grandi: sul tablet di Gio 718 MB in 300 s (2,4 MB/s) senza interruzioni -> rete di Cuya. Device helper
    2.6.14: download di Linux che riprende (Range, fino a 8 tentativi di fila senza progressi).
  - **Linux offline (14/12):** `gbos-linux.sh build-offline` (con GBOS_LINUX_R=cartella di prova, costruito sul tablet)
    + `scripts/linux/make-linux-offline.sh` -> `release/googlebook-linux-offline-20261214.tar` (325 MB: linux.json
    firmato + debian.tar.gz completo, base 0.5.1 + BASE_PKGS, marcatore /etc/gbos-linux-offline). first_setup salta
    apt se c'è il marcatore e base_ok. Prova d'installazione in cartella separata: ok in 12 s senza rete.
    Device helper 2.6.14 (NON installato sul tablet): pulsante "Installa da file" nel Terminale (stati none/error),
    legge il tar, verifica firma/dimensione/SHA-256. SERVE la nuova gbos-linux.sh (vendor): va in una 1.5.1.
    Non provato il pulsante nell'app (sul tablet di Gio Linux è installato). Copia su tablet: /data/local/tmp/gbl-offline.tar.gz.
  - Fotocamera di bassa qualità: limite noto (niente elaborazione Xiaomi).
- **In sospeso con Gio:**
  - Pulizia PC FATTA (13/12 sera, ~61 GB): tenuti release 1.0.16, 1.0.17NT, 1.0.18NT, 1.0.19NT, 1.5 (basi FROM), work/ota/1.5,
    zip 1.0.19NT e 1.5 (cancellare quando sono su MEGA). /data/local/tmp del tablet svuotata. Server pulito (13/12): restano updates/1.5, 1.0.16, channels, latest.json, linux (~58 GB liberati).
  - GitHub (risposte solo col suo OK): #12 crepitio risolto in 1.0.19 (correggere anche quanto detto prima sui
    guadagni Xiaomi), #16 microfono (fix 1.0.18, aspetta il segnalatore), #11 tastiera BT (l'utente è passato a
    crDroid), #15 carica (migliorata in 1.0.18), #14 Miracast (app in arrivo con la 1.5). PR #1–5 di fikriazhr (30/11)
    ancora da rivedere.
  - Telegram, utente "i": "brightness issue" non chiaro; proposta di risposta che chiede video e dettagli.
- **Niente committato** da diversi giorni: molti file modificati e nuovi (apps/cast, patch kernel 0069–0075, hook
  1.0.16–1.0.19 e 1.5, script). Commit solo quando Gio lo chiede.

## Stato al 3/12 — 0.5NT (storico)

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
- 10/12: ampli a posto (Digital PCM Volume 817 = 0 dB come Xiaomi/crDroid PR #2, noise gate spenti). Causa probabile:
  il nostro q6asm-dai (6.12) accoda al DSP UN periodo alla volta e il successivo solo alla risposta WRITE_DONE, senza
  guardare appl_ptr: un ritardo nella risposta = DSP senza dati = gracchio (upstream: "jitter noise"). Mainline 6.19
  (Srinivas Kandagatla, 11/2025): e386c2cf3df2 "schedule all available frames to avoid dsp under-runs",
  44432315444c "use q6asm_get_hw_pointer" + correzioni 2026 (stato, close, reset posizioni al prepare). Backport
  completo di q6asm.c/q6asm-dai.c/q6asm.h adattato al 6.12 in `patches/proposals/q6asm-mainline-underruns.diff`
  (tenuta la 0066; NON il vincolo dei periodi a 480 frame). Moduli in work/q6asm-fix/, vendor_boot di prova
  `work/q6asm-fix/vendor_boot-1.0.16-q6asm.img` (1.0.16 + solo q6asm.ko e q6asm-dai.ko). Da provare da Gio.
  Esito (Gio, 10/12): gracchia ancora spesso, la vendor_boot originale sembrava anche meglio -> scartato (sorgenti
  q6asm in work/kernel-flathub riportati all'originale).
- 10/12, DSP di protezione: debugfs `asoc/Xiaomi Pad 5/cs35l41.2-004X/DSP1/bin_file_name` = `cirrus/cs35l41-dsp1-spk-prot.bin`
  per TUTTI e 4 gli ampli: senza ACPI niente system_name, quindi il mainline non trova le tarature Xiaomi per ampli
  (`cirrus/BL-|BR-|TL-|TR-cs35l41-dsp1-spk-prot.bin`, ~500 byte diversi l'una dall'altra) e usa la generica, che è
  identica a quella BR: BL, TL e TR girano con la taratura sbagliata. Patch `patches/kernel/0069`
  (wm_adsp cerca prima `cirrus/<prefisso>-<nome>.bin`), modulo `work/wmadsp-fix/snd-soc-wm-adsp.ko`, vendor_boot di prova
  `work/wmadsp-fix/vendor_boot-1.0.16-wmadsp.img` (1.0.16 originale + solo snd-soc-wm-adsp.ko). Da provare da Gio.

### 1.0.15 stabile costruita (8/12 12:32, NON pubblicata)
- Promozione della 1.0.15NT pubblicata (8/12 01:36) con `hooks/version.sh`, `GBOS_VER=1.0.15`; log `work/build-1.0.15.log`.
  boot e vendor_boot identici alla 1.0.15NT; vendor con wifi.direct.interface. Caricatore USB-A 2,2 A ancora non provato.

## 1.0.16NT (8/12): crash di Instagram e batteria a schermo spento — costruita, da pubblicare e provare
- **Instagram (video VP9 1080p in TextureView) va in abort nel RenderThread** ("Invalid GrBackendTexture", skia
  "Could not create EGL image 0x300c"). minigbm (Cuttlefish, prebuilt) per YV12 allineava la larghezza a 32 e poi
  a 64 pixel: Y 1088, piani colore 544 byte; Turnip (fd6_layout.c, pitch dei piani R8 multiplo di 64) rifiuta l'import.
  Fix: `scripts/gpu/patch_minigbm_yv12.py` (allineamento a 128 pixel, 2 istruzioni in drv_dumb_bo_create_ex),
  anche in build_nabu.sh. NON riavviare a caldo l'allocator (`ctl.restart vendor.graphics.allocator`): la seconda
  volta il tablet si è spento.
- **Batteria a schermo spento** (misurato 8/12 su 1.0.15): 0 sospensioni (Light standby = wakelock sempre tenuto),
  ~600 processi/min dagli script gbos, ~50 avvisi SELinux/s, kmsglog con sync ogni 5 s. Fix 1.0.16: gli script
  leggono /sys/class/drm/card0-DSI-1/dpms e a schermo spento rallentano; kmsglog senza "avc: denied" e sync 30/120 s.
  Nota: i bind mount degli script da /dev (tmpfs nosuid) non partono da init (exit 127, niente transizione
  SELinux su nosuid): si provano solo con una build.
- **Da fare:** misurare il consumo a schermo spento con la 1.0.16 (scarica in % all'ora, cavo staccato); poi provare
  Light standby spento (patch display 0065 già presente) per vedere se s2idle riavvia ancora: è il risparmio grosso.
- **Light standby spento di default (1.0.16NT, ricostruita 8/12):** gbos-ota tiene il wakelock solo se
  files/ota/light_standby = 1; l'interruttore in Settings for tablet è spento se il file manca (testo: "attivalo solo
  se il tablet si riavvia"). known-issues: niente voce sui riavvii in sospensione (Gio: risolti da tempo con le correzioni del display). Nota del vecchio
  commento: s2idle su questo tablet arrivava solo agli stati superficiali -> misurare quanto si risparmia davvero.
- **1.0.16 stabile (8/12 14:17):** la 1.0.16NT con versione 1.0.16 (hook `v1.0.16-stable.sh`), boot e vendor_boot
  identici. Gio: la sospensione profonda non provoca più riavvii.

## 1.0.17NT (10/12): terminale, taratura altoparlanti, orologio — base 1.0.16 stabile
- **Terminale** (GitHub #10, sessione a parte): schede, barra dei tasti, selezione + Copia/Incolla, scorciatoie;
  gbos-linux.sh avvia ttyd con -s 9. Device helper 2.6.11. Scorciatoie da tastiera fisica non provate.
- **Audio:** patches/kernel/0069 (wm_adsp, taratura Xiaomi per ognuno dei 4 cs35l41). Gio: "si sente meglio", ma il
  gracchio resta (Gio stanco di indagarlo, rimandato). known-issues `speaker-crackle-high-volume` riscritto:
  gracchia soprattutto alla ripresa dopo un po' di silenzio, rimedio pausa/play. Prova q6asm mainline scartata.
- **Orologio:** l'RTC del PM8150 non si registrava mai (rtc-pm8xxx in deferred probe: aspetta la cella nvmem
  `rtc-offset` della SDAM, driver CONFIG_NVMEM_SPMI_SDAM non compilato). Niente /dev/rtc0: a ogni avvio Android
  partiva dalla data della build (30/11) finché non arrivava l'ora di rete. Fix: `CONFIG_NVMEM_SPMI_SDAM=m` in
  nabu_gki.fragment, `nvmem_qcom-spmi-sdam.ko` nel primo stadio (modules.load prima di rtc-pm8xxx, modules.dep
  anche nella cartella con la versione) e patches/kernel/0070 (rtc-pm8xxx: ora fuori 2026..2040 = -EINVAL). Provato
  a caldo sul tablet di Gio con insmod (senza la 0070): /dev/rtc0 ok, ma lo scostamento nella SDAM era a caso e
  hctosys ha portato l'orologio al 2072 (Linux ha perso per un attimo la rete: errore DNS in GNOME Software);
  rimesso a posto con `cmd alarm set-time`, che scrive anche lo scostamento: sul tablet di Gio ora è valido.
- known-issues: `clock-reset-after-restart` (fixed 1.0.17). Hook `scripts/release/hooks/v1.0.17.sh` (comando con
  VB_DROP nell'intestazione), moduli in `work/rtc-fix/`, log `work/build-1.0.17NT.log`.
- **Da provare dopo il flash/OTA:** `ls /dev/rtc0`, dmesg "rtc-pm8xxx ... registered as rtc0", data giusta subito
  dopo un riavvio senza rete; debugfs `asoc/Xiaomi Pad 5/cs35l41.2-004X/DSP1/bin_file_name` = `cirrus/<BL|BR|TL|TR>-...`.
- FreeNotes (ai.note...freenote): crash "EGL create context failed" (EGL_BAD_CONTEXT sul contesto condiviso, thread
  GLT_Compute) visto solo subito dopo la chiusura della pubblicità a schermo intero; senza rete (niente pubblicità)
  l'editor si apre. Con debug.hwui.renderer=skiavk crasha uguale, quindi non è HWUI su GL: nessuna correzione nella
  ROM. 1.0.17NT pubblicata senza modifiche per questo.

## 12/12: carica 9 V più veloce, gracchio e microfono (indagine)
- **Carica 9 V (issue #15):** qcom_smbx con ICL = min(3 A, corrente del contratto PD) e FCC 4 A
  (`work/charge-fix/1.0.18/`: qcom_smbx.ko + diff; sorgente già modificato in work/kernel-flathub). Prova sul tablet di
  Gio (vendor_boot `work/test-9v4a/vendor_boot-1.0.17NT-9v4a.img`, ancora flashata): caricatore PC 9 V/3 A, ~3,85 A
  in batteria (~15,7 W, prima 11,4), 47->59% in 15 min, batteria 24->31 °C. Da mettere nella prossima build.
- **Gracchio altoparlanti:** c'è anche con tinyplay diretto sul PCM 0 (senza HAL; Gio lo sente) e peggiora con
  PCM Source = ASP (senza DSP di protezione: in più "tac tac"). Registrazioni col microfono interno (tinycap durante
  tinyplay, file in scratchpad, non tenuti): bande di rumore ~8,5 kHz a tratti, molto variabili fra giri identici;
  misura sporcata dai rumori della stanza, non conclusiva. Pausa/play rapida lo toglie: con standby AudioFlinger 3 s
  la pausa lascia il PCM aperto ma senza dati -> XRUN -> re-prepare di q6asm (gli ampli non vengono toccati) =>
  ipotesi: stato sbagliato all'avvio dello stream lato q6asm/ADSP, che il re-prepare sistema.
  Xiaomi originale (device tree LineageOS dev-harsh1998/android_device_xiaomi_nabu, audio/mixer_paths.xml): PCM Source
  **ASP** (protezione sull'ADSP con `capi_v2_cirrus_sp.so`, non sull'ampli), ASPRX1/2 slot 4/5 + Channel Swap sugli
  ampli di destra, AMP PCM Gain 18 (noi 10), DRE on, Soft Ramp 4 ms, Noise Gate 0x3F75, VPBR cfg 0x02005308,
  Class-H on, file "music" (fast use case) per ampli. I file `*-music.txt` (driver Windows remtrik-stuff e
  TheMuppets) sono parametri CSPL: provati da root via `CSPL_UPDATE_PARAMS_CONFIG` + `CSPL_COMMAND`=8 (accettati,
  stato RUNNING, ~-3 dB a 55 Hz) -> Gio: "uguale". Script in scratchpad (apply_music.sh). TheMuppets ha anche
  `*-cs35l41-dsp1-spk-cali.bin` + `cs35l41-dsp1-spk-cali.wmfw` (calibrazione) che non usiamo.
  Visto anche `q6asm-dai ... command[0x10bdb] not expecting rsp` con un blocco di 6 min di tinyplay/tinycap.
- **Microfono / DSP audio che parte tardi:** 2 avvii su 7 (log in /data/vendor/gbos-kmsg): l'ADSP si accende ma
  non attiva il satellite SLIMbus (niente "SLIM SAT", QMI -110 a ogni tentativo; in uno timeout sysmon già
  all'avvio). Si sblocca solo quando l'ADSP va in crash/recovery (lì a ~116 s, innescato dal crash dell'SLPI
  "sensor_process frpc_dsp" a ~90 s, che negli avvii buoni non tocca l'ADSP). Idee: avviare l'ADSP da solo prima di
  CDSP/SLPI (gbos-dsp-start.sh) e riavviarlo subito (prima che il WCD934x si registri) se entro ~15 s non arriva
  "SLIM SAT"; verificare con una serie di riavvii. "Port Closed TX port" nei log è normale.
- 12/12, pausa/play automatica in q6asm-dai (XRUN una volta 150 ms dopo lo start -> l'HAL rifà prepare = nuova
  sessione ASM; diff e vendor_boot di prova in `work/test-q6restart/`, con anche qcom_smbx 9 V): scatta (dmesg
  "playback restarted once") ma il gracchio resta -> NON è lo stato della sessione q6asm all'avvio. Sorgente
  q6asm-dai riportato all'originale; sul tablet gbos_restart_ms messo a 0 a caldo. Gio: in ReVanced il gracchio a
  volte passa da solo dopo un po'; in YouTube su Chrome gracchia e pausa/play non serve (anche prima).
  HAL = AIDL example dell'APEX com.android.hardware.audio (StreamAlsaMonoPipe: transfer -> MonoPipe non bloccante
  -> thread out_0 -> pcm_write; nessun "dropping"/"Error writing into ALSA" nel logcat). In una pausa l'HAL riceve
  pause+flush+standby e chiude il PCM (quindi pausa/play riapre anche porta AFE/TDM e ampli, non solo ASM).
  Prossimo: con Chrome che gracchia (riproducibile) resettare a caldo un pezzo alla volta (ampli: PCM Source
  DSP->ASP->DSP o DSP1 Preload off/on; poi AFE) e far dire a Gio quale lo toglie.
- **12/12 microfono (#16), fix scritto, da provare con una build:** `scripts/dsp/gbos-dsp-start.sh` avvia l'ADSP da
  solo e, se entro 12 s da "running" il codec non si registra su SLIMbus (manca
  `/sys/bus/slimbus/devices/217:250:1:0/wcd934x-codec.*`, creato da wcd934x_slim_status_up), riavvia l'ADSP (max 2
  volte), solo se il dispositivo slim si legge e la scheda audio non c'è; poi avvia CDSP e SLPI. Log in kmsg
  ("gbos-dsp: ..."). Avvio buono attuale: ADSP up ~21,3 s, codec e scheda ~22,2 s. Avvio cattivo (kmsg-00064, 11/12):
  ADSP up a 31,2 s (10 s tardi, partito insieme a CDSP/SLPI), nessun SLIM SAT fino al crash a 117 s. Funzioni
  provate a secco sul tablet (mksh). Da verificare: serie di riavvii (grep "gbos-dsp" nei kmsg) e microfono dopo
  un eventuale riavvio precoce.

## 1.0.18NT (12/12): carica 9 V più veloce, avvio dell'ADSP — base 1.0.17NT
- Hook `scripts/release/hooks/v1.0.18.sh` (comando nell'intestazione), log `work/build-1.0.18NT.log`.
  vendor_boot: qcom_smbx.ko di `work/charge-fix/1.0.18/` (= quello provato), sorgente in patches/kernel/0071.
  vendor: gbos-dsp-start.sh nuovo (ADSP da solo + riavvio precoce se il codec non arriva, vedi sopra).
- Changelog 1.0.18; known-issues `microphone-slow-sound-start` fixed 1.0.18 (DA CONFERMARE con la serie di riavvii:
  se non regge, togliere il fixed).
- Da verificare dopo il flash: kmsg "gbos-dsp: ADSP pronto, codec su SLIMbus (riavvii: N)" a ogni avvio, sensori e
  rotazione ok (SLPI parte ~1 s dopo), carica 9 V come nella prova, microfono (Settings for tablet > Microphone).

## 1.0.19NT (13/12): crepitio, spegnimenti spontanei, Wi-Fi — base 1.0.18NT
- **Crepitio risolto (Gio: "non sento più il crepitio"):** non era il DSP degli ampli. Con kprobe su snd_pcm_stop /
  snd_pcm_prepare / q6asm_dai_trigger: da Android ogni suono breve faceva start -> underrun (state=4) dopo 60-150 ms
  -> prepare -> start, 25 volte in 3 s. libalsautils dell'HAL dimensiona il ring ALSA = 1 blocco di AudioFlinger
  (4096 campioni, period_count 4) e tinyalsa parte a metà: l'avvio del DSP (assorbe più del tempo reale) lo svuota.
  Leva AOSP `ro.hardware.audio.tinyalsa.period_size_multiplier` (vendor build.prop): 2 = ancora underrun, 3 = un
  underrun raro a metà riproduzione (Gio sentiva un leggerissimo crepitio), **4 = pulito** (scelto). Il backport
  q6asm (work/q6asm-fix/) NON serve. Inoltre curve altoparlanti a -8,5 dB (work/volcap/, clipping ad alto volume) e
  guadagni ampli 847/18 (Harshit Jain, nabu-ack; prima 817/10).
- **Spegnimenti spontanei** (crash a ripetizione del sensor_process SLPI con il tablet che entra/esce dalla
  sospensione; una volta tempesta di interrupt wcd934x "Failed to read IRQ status: -13" con SLIMbus sospeso):
  patches/kernel 0072 (wcd934x: disable_irq/enable_irq nelle ops PM di sistema), 0073 (fastrpc: notifier PM che
  manda SIGTERM a hexagonrpcd e aspetta 2,5 s, parametri `gbos_quiesce`/`gbos_quiesce_settle_ms`; + double free
  upstream), 0074 (rtc-pm8xxx: write-1-to-clear dello stato allarme, da nabu-ack). gbos-sensors.sh: riavvio di
  hexagonrpcd dopo 6 s (non durante la finestra di sospensione) e wakelock di 12 s all'avvio. **NON provato dal vivo**
  (fastrpc è in vendor_boot): dopo il flash controllare kmsg "fastrpc: gbos: hexagonrpcd fermato", rotazione dopo lo
  standby, niente "USER-PD DOG" a ripetizione, niente spegnimenti con Light standby spento.
- **Wi-Fi:** 0075 (ath10k_core: SINGLE_CHAN_INFO_PER_CHANNEL forzato sul WCN3990, da nabu-ack): spariscono i
  "chan info: invalid frequency 0" a ogni scansione (provato a caldo ricaricando ath10k_core+snoc). ATTENZIONE: i CRC
  dei simboli esportati da un modulo ricompilato qui non coincidono con quelli dei moduli della release (il vecchio
  ath10k_snoc non si carica col nuovo core): ricompilare e spedire insieme tutti i moduli che li importano.
- Moduli in `work/suspend-fix/1.0.19/` (wcd934x, fastrpc, rtc-pm8xxx, ath10k_core/snoc/pci), build con
  `make ... modules` completo in work/kernel-flathub-out (il build del singolo .ko fallisce in modpost).
- nabu-ack guardato: già nostro il fix slot TDM cs35l41; non presi lo stack di sospensione nabu (troppo grande),
  drm/msm snapshot in sospensione, hci_qca rails sempre accese (forse utile per "bluetooth-stuck-at-start", da
  provare a parte), macaddr ath10k (MAC casuale a ogni avvio, il seriale DMI non esiste su ARM).
- Device helper 2.6.12 (changelog 1.0.19 nella schermata di benvenuto). Hook `scripts/release/hooks/v1.0.19.sh`.
- Sul tablet di Gio prima della prova: vendor_boot di prova q6asm (work/q6asm-fix/) e ath10k ricaricato a caldo; la
  1.0.19NT sostituisce tutto.

## Trasmissione schermo / Miracast (13/12) — app com.gbos.cast, per la 1.5
Android 16 non ha più il motore Miracast (`listenForRemoteDisplay is no longer supported`, niente stack wfd
Qualcomm), quindi la sorgente Wi-Fi Display è tutta nell'app `apps/cast` (targetSdk 35, privilegiata in system_ext):
- `Cast.java`: Wi-Fi Direct (WifiP2pManager, solo schermi con WfdInfo di tipo sink), connect PBC con
  groupOwnerIntent 0, stati IDLE/SEARCHING/CONNECTING/STARTING/CASTING, timeout 60 s + 45 s.
- `WfdSession.java`: server RTSP su TCP 7236, M1–M7, keep-alive ogni 20 s, TEARDOWN, wfd_idr_request.
  Sceglie CEA 1280×720p30 (bit 5) → p60 (bit 6) → 640×480; audio AAC se offerto, altrimenti LPCM.
- `TsMux.java`: PAT/PMT, video PID 0x1011 (0x1B, PCR), audio 0x1100 (0x0F AAC ADTS / 0x83 LPCM con
  descrittore `83 02 46 3f` e intestazione `a0 06 00 11` + 480 campioni big-endian, come il vecchio sorgente AOSP).
- `RtpSender.java`: RTP PT 33, 7×188 byte, porta locale 19000.
- `MediaPipe.java`: MediaProjection → VirtualDisplay AUTO_MIRROR → encoder AVC CBP (6 Mbit/s a 720p, I-frame ogni
  1 s, ripete l'ultimo fotogramma); audio: AudioPolicy loop-back (riflessione, serve MODIFY_AUDIO_ROUTING:
  il tablet tace) → altrimenti AudioPlaybackCapture → altrimenti silenzio; AAC 192 kbit/s.
- UI curata (Ui.java del Device helper copiato da build.sh), riquadro rapido CastTile, notifica con Interrompi.
- Root: `gbos-ota.sh` gestisce `files/ota/wfd` (on/off): `wpa_cli -i wlan0 WFD_SUBELEM_SET 0 000600101c440032` +
  `SET wifi_display 1`. Quest'ultimo fallisce finché non c'è p2p-dev-wlan0 (compare quando l'app usa il Wi-Fi Direct):
  si riprova a ogni giro, stato in `wfd_status` (on/off/wait). `cast_tile` sostituisce il riquadro "cast" di sistema.
- Hook `scripts/release/hooks/v1.5.sh`: APK in priv-app/GbosCast, privapp MODIFY_AUDIO_ROUTING + CAPTURE_AUDIO_OUTPUT
  (gli unici privilegiati chiesti: verificato), gbos-ota.sh nuovo.
Provato: sul PC con finto sink Python (RTSP completo, AAC e LPCM, PMT CRC ok, 0 errori di continuità, 120/120
fotogrammi decodificati). Sul tablet: app installata (adb, utente), Wi-Fi Direct si attiva, WFD IE + wifi_display=1
accettati da wpa_supplicant. NON provato: trasmissione con una TV/chiavetta vera (nessuno schermo trovato in casa,
tablet bloccato col PIN), UI a schermo, cattura audio via policy (da app di sistema).

- **Kernel panic in sospensione (14/12 ~21:23, 1.5 con vendor_boot originale, in carica al 99%):** boot reason
  "kernel_panic, UBSAN: array index out of bounds: Fatal exception in interrupt". pstore (console-ramoops, copia in
  /data/vendor/gbos-kmsg/kmsg-00090-*.pstore-prev.txt, molto rovinata): a 3488 s SLPI watchdog + firmware WLAN crash
  (whal_retention.c), poi pm_suspend: errori UFS (hibern8 exit failed -11), stallo RCU, NMI hard lockup (CPU0 in
  kick_all_cpus_sync da freeze_processes), WARNING rpmh_write_batch (cpufreq_hw → icc_set_bw → bcm_voter → rpmh:
  timeout 10 s). Il panic: tcs_tx_done → rpmh_tx_done → complete() su una completion già liberata da
  rpmh_write_batch dopo il timeout (rpmh.c: "Better hope they never finish") → UBSAN in queued_spin_lock_slowpath.
  Cioè: causa vera = RPMh/RSC che non risponde durante la sospensione; il panic è la conseguenza (use-after-free noto
  del mainline). qcom_rpmh è un modulo (vendor_boot): possibile correzione senza toccare boot.img = non liberare il
  buffer dopo il timeout (piccola perdita invece del panic). Il blocco di fondo resta da capire.
  → Patch 0077 (rpmh.c: al timeout return senza kfree). Modulo work/rpmh-fix/qcom_rpmh.ko con i CRC esportati copiati
  dalla release (il nostro albero dà CRC diversi: senza la copia clk-rpmh/icc-bcm-voter/rpmhpd/regulator non si
  caricherebbero → niente avvio). vendor_boot di prova: work/rpmh-fix/vendor_boot-1.5-vpbr-rpmh.img (VPBR + rpmh),
  1.5.1NT RICOSTRUITA alle 21:34 con VPBR + rpmh + hid_wake_up=false (verificata; rpmh non ancora provato sul tablet).
  Pubblicazione veloce: AUTO_FROM=0 ONLY_INC=1 FROM=v1.5 (solo incrementale dalla 1.5; il resto va caricato dopo).
- **1.5.2NT (14/12 sera):** la 1.5.1NT era già stata pubblicata da Gio alle 19:20 (build delle 19:02: senza
  hid_wake_up=false e senza rpmh) e il suo tablet la usa (slot a). Nuova versione 1.5.2NT = 1.5 + VPBR + rpmh (0077) +
  hid_wake_up=false + idc + gbos-linux offline + Device helper 2.6.15 (changelog 1.5.2), hook v1.5.2NT.sh.
  release/googlebook-nabu-v1.5.1NT = ricostruzione della build pubblicata, verificata IDENTICA bit per bit (hash di
  tutte le partizioni confrontati col manifest di work/ota/1.5.1NT/payload.bin, script work/rpmh-fix/payload_hashes.py);
  la build delle 21:34 mai pubblicata è in release/googlebook-nabu-v1.5.1NT-nonpubblicata (si può cancellare).
  Pubblicazione: AUTO_FROM=0 ONLY_INC=1 FROM="v1.5.1NT v1.5" (solo incrementali; il pacchetto completo dopo).
- **1.5.2NT installata da Gio (slot b, 21:49):** VPBR attivo sui 4 ampli, qcom_rpmh caricato = il nostro (build ID
  c7d1e474…), hid_wake_up=false. Prova penna a schermo spento, 4 min senza toccare: 0 ricollegamenti, schermo mai
  acceso (prima: ricollegamento e accensione ogni ~64 s). Da confermare con una notte intera in custodia.

## 1.5.2 stabile (19/12 08:36, NON ancora pubblicata)
- La 1.5.2NT con versione 1.5.2 (hook `scripts/release/hooks/v1.5.2-stable.sh`, solo version.sh); boot.img e
  vendor_boot.img identici alla NT (verificato con cmp). Log `work/build-1.5.2.log`, EXIT=0.
- Pubblicazione (Gio): `FROM="release/googlebook-nabu-v1.5 release/googlebook-nabu-v1.5.1NT release/googlebook-nabu-v1.5.2NT"
  bash scripts/update/publish.sh release/googlebook-nabu-v1.5.2 1.5.2 "<note>"`.

## 19/12: 1.5.2 pubblicata, Apps Lab, eco/ticchettio con TikTok (fix q6asm-dai pronto, NON provato)
- **1.5.2 stabile pubblicata** da Gio (published.log 19/12 07:54Z).
- **Apps Lab** (Googlebook Labs, `com.google.android.desktop.lion`, updater già in product/priv-app): la nostra base
  È Android 17 CL3B.260622.301.R2 (non 16: solo il kernel è android16-6.12). Abilitato da Gio, funziona sul Pad 5:
  proot (`libguestrun.so`, UID dell'app, niente VM/namespace), Debian 13, compositor Wayland wlroots compilato sul
  tablet, finestre AHardwareBuffer senza copia, GPU gfxstream (Mesa 26.3 compilata sul tablet), microfono, webcam,
  appunti, notifiche, stampa. Setup 414 s, 565 pacchetti; VS Code installato. Display annunciato a 60 Hz.
- **Eco/"audio doppio" e ticchettio solo con TikTok** (spariscono a TikTok chiuso). Esclusi: microfono/loopback nel
  mixer (IIR/RX MIX a ZERO), due app insieme, underrun, guadagni 847/18 (test con 4 clic a 1,3 s: nessuna copia,
  solo riflessi della stanza a -25/-33 dB). **Causa trovata:** q6asm-dai aggiorna la posizione solo a WRITE_DONE
  (una volta per periodo); con period_size_multiplier=4 (1.0.19) il periodo è 4096 campioni = 85 ms ->
  AudioTrack.getTimestamp a dente di sega ±43 ms (std 24,6 ms, test silenzioso Ts.java), AudioFlinger "Timestamp
  stats" jitter -85/+86 ms, disc=220. I lettori video correggono di continuo l'audio.
- **Fix:** `patches/proposals/q6asm-dai-posizione-dentro-il-periodo-NON-SERVE.patch` (posizione
  interpolata col tempo dall'ultimo WRITE_DONE, < 1 periodo, monotona; parametro `pointer_interpolate`, 0 = come
  prima, si cambia a caldo in /sys/module/q6asm_dai/parameters/). Buffer anti-crepitio invariato. Modulo
  `work/q6pos-fix/q6asm-dai.ko` (build make diretto in kernel-flathub-out; 61 CRC importati = release, anche
  ktime_get e param_ops_bool; non firmato come VPBR/rpmh). vendor_boot di prova
  `work/q6pos-fix/vendor_boot-1.5.2-q6pos.img` (= 1.5.2 + solo q6asm-dai, script `work/q6pos-fix/mkvb.sh`).
  **PROVATO 19/12 18:53 (slot a): NON SERVE.** Modulo caricato (pointer_interpolate=Y), ma il test dei timestamp
  dà lo stesso dente di sega (std 24,7 ms, passi di 3764 frame ogni 85 ms): Android non legge la posizione dal
  driver di continuo, la prende dall'HAL una volta per scrittura di AudioFlinger (HAL frame count 4096 = 85 ms).
  Il problema va cercato nell'HAL AIDL di esempio (AHAL_StreamAlsaMonoPipe, refinePosition/getObservablePosition)
  o nella dimensione del blocco di AudioFlinger. 0078 da non mettere in release così com'è.
  (Procedura originale:) Gio flasha su vendor_boot dello slot attivo; poi `cat /sys/module/q6asm_dai/parameters/pointer_interpolate`
  = Y, rifare il test dei timestamp (atteso std di pochi ms), ascoltare TikTok (eco/ticchettio) e che il crepitio non
  torni. Ripristino: vendor_boot della 1.5.2.
- Nota build: `build_flathub_kernel.sh` ora si ferma ("manca CONFIG_RUST": la .config di kernel-flathub-out ha RUST
  spento da una build precedente); per i singoli moduli si usa make diretto come per VPBR/rpmh.

## 19/12 sera: VERA causa dell'eco/ticchettio trovata, fix nell'HAL audio, 1.5.3NT costruita (NON flashata)
- La 0078 (kernel) non serve: Android non legge la posizione da ALSA. L'HAL è l'esempio AOSP nell'APEX vendor
  com.android.hardware.audio (StreamPrimary su StreamAlsaMonoPipe). Due difetti:
  1. StreamPrimary::refinePosition non fa nulla -> ad AudioFlinger arriva "frame ricevuti, uptimeNanos()": salti di
     4096 frame (85 ms, = buffer HAL da ModulePrimary::getNominalLatencyMs 85 ms), errore +-43 ms, e senza i ~430 ms
     di buffer (pipe + ALSA 16384). Le app video ricorreggono la sincronia: eco, suono doppio. Anche con Instagram.
  2. StreamPrimary::transfer regola il ritmo con l'orologio e quando resta indietro SCARTA il blocco dopo
     ("skipping transfer", 85 ms di audio buttati; ripiego per l'emulatore b/302587331): ticchettio.
  period_count 8 (resetprop) provato: nessun effetto (il salto è del buffer HAL, non del periodo ALSA).
- Fix: shim scripts/audio/audiopos/gbos_audiopos.c (LD_PRELOAD nel servizio vendor.audio-hal-aidl):
  - aggancia proxy_open/close/write_with_retries/get_presentation_position di libalsautilsv2 (struttura proxy:
    pcm 0x48, frame_size 0x50, transferred 0x58) e toglie i frame fermi fra AudioFlinger e ALSA (pipe + thread I/O);
  - se il build-id del binario HAL è 907b93d3543e09ef62b0e71311b7288a, cambia 2 voci nelle 6 vtable di StreamPrimary
    (dirette 0x11ead8/0x11ee30/0x11f0a8 e del sotto-oggetto virtuale 0x11eba8/0x11ef00/0x11f178, voce transfer e +8
    refinePosition): refinePosition -> StreamAlsaBase::refinePosition (0xd63b0, solo uscita, non stub);
    transfer (uscita) -> attesa di posto nella MonoPipe (MonoPipe::availableToWrite di libnbaio_mono, mSinks a 0xf0)
    e coda totale (ALSA + pipe + thread I/O) entro 3/4 del buffer ALSA, poi StreamAlsaMonoPipe::transfer (0xd5a70):
    niente ritmo a orologio, niente "skipping transfer", niente "dropping 4096 frames".
  - Il q6asm aggiorna hw_ptr solo a fine periodo ma ALSA dà l'ora della lettura: la posizione riportata porta l'ora
    in cui è cambiata (osservata ogni 1 ms durante l'attesa in transfer; solo aumenti); ferma da > 2 periodi -> ora
    attuale. Offset dal disassemblato + simboli di .gnu_debugdata. HAL diverso -> vtable non toccata.
  - Storia delle prove dal vivo (HAL rilanciato con lanciatore su tmpfs in /apex/.../bin/hw, solo in RAM):
    1) solo vtable dirette: nessun effetto (il worker chiama dal sotto-oggetto virtuale); 2) + thunk: errore da std
    24,6 a 2,9 ms, ma Gio sentiva ancora eco+ticchettio: "dropping 4096 frames" ogni 20-40 s (pipe traboccata,
    il ritmo a orologio è più veloce del consumo della scheda; prima la stessa cosa la faceva lo scarto);
    3) attesa di posto nella pipe: niente perdite, ma ALSA sempre pieno = ~0,5 s di ritardo (Gio lo notava);
    4) coda a 3/4 (170-256 ms) + ora del cambio di posizione: +-6 ms (99%), solo i primi ~50 ms di una traccia fuori;
    5) FINALE: prima si scrive, poi si aspetta coda <= meta' buffer ALSA (l'attesa prima della scrittura aggiungeva
       ~75 ms); latenza dichiarata 256 ms (buffer minimo app 12288). Ts 2,8 ms; ritardo dichiarato (Lat) 420 ms.
  - Il DSP (q6asm) prende il periodo k+1 appena finito k (un solo buffer in volo): servono sempre >= 1 periodo
    scritto oltre hw_ptr, altrimenti suona dati di un giro prima (341 ms: eco!). Meta' buffer = 2 periodi di margine.
  - Prova acustica (clic -> microfono, scratchpad lat/Rt.java, udibile): originale 572 ms, shim 814 ms prima del
    punto 5. L'originale è "corto" perché butta audio: 6 "skipping transfer" durante le prove. Da rifare col finale.
- Attenzione LD_PRELOAD: init -> hal_audio_default dà AT_SECURE=1 (visto nell'auxv dell'HAL effetti) e il linker
  ignorerebbe LD_PRELOAD: serve (allow init_202604 hal_audio_default (process (noatsecure))) in vendor_sepolicy.cil
  (niente policy precompilata nel vendor, si ricompila dai CIL). La libreria va in /system_ext/lib64: il namespace
  dell'APEX permette solo apex, /system e /system_ext (non /vendor).
- Release: bash scripts/audio/audiopos/build.sh, poi hook scripts/release/hooks/v1.5.3NT.sh (vendor: gbos-audiopos.rc
  con "override" + regola sepolicy; system_ext: lib). boot e vendor_boot = 1.5.2. DA PROVARE dopo il flash:
  logcat | grep gbos_audiopos deve dire "attivo" e "StreamPrimary: posizione da ALSA, ritmo dato dalla scheda audio"; pidof
  android.hardware.audio.service-aidl.example; test Ts (scratchpad) +-6 ms; logcat senza "dropping"; niente avc su
  hal_audio_default. Se l'audio non parte: tornare alla 1.5.2.
