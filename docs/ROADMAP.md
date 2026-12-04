# Roadmap

Ordine consigliato, dal più utile e meno costoso. 🟢 poco · 🟡 medio · 🔴 tanto lavoro.

## 1. Rifiniture (con `scripts/release/patch_release.sh`, senza ricostruire tutto)
- 🟢 **Luminosità** — fatto in v0.1.1 (etichetta SELinux `sysfs_leds` sulla retroilluminazione KTZ8866).
- 🟢 **Bloccare gli aggiornamenti di sistema Google** che non possono funzionare (setup e Impostazioni).
- 🟢 **Skip del setup integrato nella ROM** (oggi è nell'installer, passo 5).
- 🟢 **Ricarica della penna anche col cavo collegato** (EPT_OCP: limite di corrente del P9418 / sorgente del boost).

## 2. Aggiornamenti
**Novità (28/11/2026):** Google propone già via OTA `CL3B.260622.286.R2` (build 16833189, patch 2026-11-01),
mentre il catalogo delle recovery ha ancora `CL3B.260622.276.R5` (16693588, base della v0.1.x).
I pacchetti OTA ufficiali (link trovati nei dati di Play Services sul tablet):
- completo, 2,94 GB: `https://ota.googlezip.net/packages/ota-api/package/b079a4154df2d3aa6bf5910218031a77b159f4a3.zip`
- incrementale da 16693588, 0,18 GB: `https://ota.googlezip.net/packages/ota-api/package/ce9b569334fea5087a89bc1965b7c2e4714af31f.zip`
Il pacchetto completo basta per ricostruire il port (estrarre `payload.bin` → partizioni) senza la recovery da 18 GB.
Sul tablet l'OTA di Google fallisce in sicurezza: `update_engine` rifiuta il super da 8,5 GB (si aspetta 12 GB).

- 🟡 **`update_from_official.sh`**: da una nuova versione ufficiale di Googlebook OS (mica) a una nuova release.
  Richiede di ricostruire l'ambiente completo (immagini Google, kernel, Mesa, toolchain) — vedi README.
- 🟡 **Hetzner Storage Box** come archivio degli aggiornamenti: caricamento solo con chiave SSH,
  download con un sotto-account in sola lettura limitato a `/updates/`, `latest.json` con versione e SHA-256.
- 🟡 **Notifica "nuova versione disponibile"** nell'app Device helper.
- 🔴 **Aggiornamento dal tablet** — in prova con la v0.1.3: `make_ota.sh` crea un OTA completo firmato (RSA 4096,
  `ota_key.pem`), il servizio `gbos-ota` lo passa a `update_engine`, `gbos-slot` attiva il nuovo slot nella GPT.
- 🟡 **Aggiornamenti incrementali** (come su Android): il payload contiene solo i blocchi cambiati
  (SOURCE_COPY dalla versione installata + REPLACE_XZ dei blocchi nuovi), pochi MB invece di 2,8 GB.
  `publish.sh` pubblica incrementale (dalla versione precedente) + completo; l'app usa l'incrementale se la versione
  installata coincide e ripiega sul completo se fallisce.
- 🟡 **Canali test/stable** e `update_from_official.sh` automatico dalle nuove release Google.

## 3. Hardware mancante
- 🟡 **Audio con protezione degli altoparlanti**: firmware CS35L41 già caricato, servono la calibrazione per
  ogni altoparlante e i file di taratura; poi volume pieno senza gracchiare.
- 🔴 **Rotazione automatica**: SLPI acceso; mancano `hexagonrpcd` (registro sensori) e un client SSC per
  l'accelerometro LSM6DSO; poi rotazione dall'app Device helper.
- 🔴 **Microfono e cuffie** (codec WCD9340 via SLIMbus, funzionante dopo i fix).
- 🔴 **Fotocamere** (CAMSS + sensori + libcamera): progetto sperimentale, ultimo.

## 4. Prima di un uso quotidiano
- 🟡 Togliere le impostazioni di debug: adb aperto, shell di root, dati non cifrati, domini SELinux permissivi.
- 🟡 Profilo della batteria nel fuel gauge (percentuale precisa).
