# Googlebook Linux

Modulo Android opzionale per Xiaomi Pad 5 (nabu). Obiettivo: Debian ARM64, Terminale e app Wayland/X11 in finestre Android indipendenti. Nessuna build della ROM, nessun flash, nessun root.

## Stato: verifica di compatibilità

Base di prova: [MagicDesk 2.3.3](https://github.com/mekhontsev/magicdesk/releases/tag/v2.3.3), sorgente `186ebdca8bfc6400dd61e9b86fffcf2917d6d43b`. L’APK upstream include Shroot User: Debian dovrebbe girare con i permessi dell’app, non della shell ADB. Usare solo l’esecutore **User**; non sostituire il launcher o attivare Shizuku, accessibilità o automazione.

- APK: `MagicDesk-2.3.3.apk` (ARM64), SHA-256 `532ab5762ed9d7385b34ef78c681606d795b1a945a98a5ac30dbd41dbb0d38d0`.
- Certificato APK SHA-256: `3af3fef895acbc9cb77bfdbb7e9179429570721497e36ec1e41968c94b529950`.
- L’APK upstream serve solo per la prova. Non dichiara `MANAGE_EXTERNAL_STORAGE` e **non** offre l’accesso diretto richiesto ai file condivisi.

Prova sul tablet: con Android utente 10 e SELinux enforcing, aprire il Terminale **User** ed eseguire `shroot --probe`. Poi avviare Debian, provare `apt`, aprire un client Wayland e uno X11 accanto a una finestra Android, e verificare input, ridimensionamento e chiusura indipendente. Una singola finestra con un desktop Linux dentro non conta. Servono esiti sul tablet prima di preparare la variante `GbosLinux.apk`.

## Memoria condivisa nella variante Googlebook

Dopo consenso nella schermata Android «Accesso a tutti i file», Debian deve accedere direttamente a Download, Documenti e Foto sotto `/mnt/android`, anche da app grafiche. I percorsi vanno ricavati dall’utente Android attivo; niente accesso ai dati privati delle altre app. Il permesso Android è più ampio delle tre cartelle esposte nel menu: Shroot non è una barriera per programmi non fidati. Senza consenso il Terminale e le app Linux devono funzionare senza i collegamenti alle cartelle.

MagicDesk e la futura variante derivata sono GPLv3. Distribuire eventuale APK modificato con avvisi e sorgente corrispondente, separatamente dalla ROM.
