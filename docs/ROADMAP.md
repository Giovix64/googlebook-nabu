# Roadmap

Ordine consigliato, dal più utile e meno costoso. 🟢 poco · 🟡 medio · 🔴 tanto lavoro.

## 1. Rifiniture (con `scripts/release/patch_release.sh`, senza ricostruire tutto)
- 🟢 **Luminosità** — fatto in v0.1.1 (etichetta SELinux `sysfs_leds` sulla retroilluminazione KTZ8866).
- 🟢 **Bloccare gli aggiornamenti di sistema Google** che non possono funzionare (setup e Impostazioni).
- 🟢 **Skip del setup integrato nella ROM** (oggi è nell'installer, passo 5).
- 🟢 **Ricarica della penna anche col cavo collegato** (EPT_OCP: limite di corrente del P9418 / sorgente del boost).

## 2. Aggiornamenti
- 🟡 **`update_from_official.sh`**: da una nuova versione ufficiale di Googlebook OS (mica) a una nuova release.
  Richiede di ricostruire l'ambiente completo (immagini Google, kernel, Mesa, toolchain) — vedi README.
- 🟡 **Hetzner Storage Box** come archivio degli aggiornamenti: caricamento solo con chiave SSH,
  download con un sotto-account in sola lettura limitato a `/updates/`, `latest.json` con versione e SHA-256.
- 🟡 **Notifica "nuova versione disponibile"** nell'app Device helper.
- 🔴 **Aggiornamento dal tablet** (OTA A/B firmato con una nostra chiave tramite `update_engine`).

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
