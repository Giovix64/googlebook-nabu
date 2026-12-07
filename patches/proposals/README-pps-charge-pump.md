# Carica rapida PPS con la pompa di carica LN8000 (proposta, NON in build)

Stato al 6/12/2026: solo studio e piano. Nessun codice scritto, nessuna modifica al kernel.
Coordinarsi con l'altro utente che lavora sulla batteria prima di scrivere il driver.

## Situazione oggi (kernel 1.0.x, `work/kernel-flathub`)

- Carica solo dal caricatore normale del PM8150B (`qcom_smbx`), ICL fisso 1,5 A (`SDP/CDP/DCP_CURRENT_UA`).
- PD: sink-pdos `PDO_FIXED(5000,3000)` + `PDO_VAR(5000,9000,3000)`, nessun APDO, quindi PPS mai richiesto.
- Misure (log `scripts/debug/gbos-charge-log.sh`): PC 5 V / 3 A; caricatore Nintendo 5 V / 1,5 A (offre solo
  5 V 1,5 A e 15 V 2,6 A, `[mismatch]` perché sotto i 10 W di `op-sink-microwatt`).
- `ln8000_charger.c`: il driver mette la pompa in SWITCHING a ogni inserimento USB (`ln8000_notifier_call`) e la
  rimette in STANDBY dopo ~1 s perché VBUS < 2×VBAT (`v_offset < 100 mV`). Innocuo a 5 V ma da togliere: col
  PPS la pompa deve accenderla solo il gestore.
- tcpm supporta già il PPS via la power_supply `tcpm-source-psy-*`: `online=2` (TCPM_PSY_PROG_ONLINE), poi
  `voltage_now` / `current_now` scrivibili (passi 20 mV / 50 mA). Serve però un `PDO_PPS_APDO` nei sink-pdos.

## Come fa la ROM Xiaomi (MiCode `nabu-r-oss`, `drivers/power/supply/ti/pd_policy_manager.c`)

Copia locale (sparse): `work/xiaomi-nabu-kernel/`. DTS nabu: LineageOS `android_kernel_xiaomi_sm8150`,
`arch/arm64/boot/dts/qcom/xiaomi/overlay/nabu/nabu-sm8150.dtsi`.

Macchina a stati, lavoro ogni 500 ms (200 ms in ENTRY_2):
1. ENTRY: PPS solo se APDO con max ≥ 10 V e ≥ 2 A (max 11 V), VBAT ≥ 3,5 V, VBAT < limite − 50 mV, livello < 95%,
   batteria verificata, temperatura 10–45 °C (isteresi 2 °C), livello termico < 13. Altrimenti carica normale.
2. ENTRY_1: chiede VBUS = 2×VBAT + 400 mV, IBUS = min(APDO, FCC/2).
3. ENTRY_2: aggiusta di 20 mV finché VBUS misurato è in [2×VBAT+350, 2×VBAT+600]; dopo 60 tentativi ritenta una
   volta, poi esce.
4. ENTRY_3: accende la pompa (SWITCHING), poi limita/spegne il caricatore normale.
5. TUNE: ogni 500 ms ±1 passo da 20 mV, il minimo fra: anello VBAT (limite), anello IBAT (FCC), anello IBUS
   (FCC/2), regolazione hardware VBAT (−3 passi), allarmi OVP/OCP del bus (−1). In CV riduce l'FCC di 200 mA
   ogni 2,5 s. Esce per: guasto termico (ferma tutto), guasti OVP/OCP, fine taper (VBAT > limite − 80 mV e
   IBAT < 2,3 A per 25 s), temperatura fuori range, pompa spenta da sola.
6. EXIT: torna a 5 V fissi, spegne la pompa, riaccende il caricatore normale; ricomincia da ENTRY se recuperabile.

Valori DTS Xiaomi nabu (`usbpd_pm`): bat-volt-max 4500 mV, ffc 4480, non-ffc 4450, bat-curr-max 6000 mA,
bus-volt-max 12000 mV, bus-curr-max 3000 mA, warm 45 °C. PM8150B: usb-icl 3 A, fcc-max 5,9 A.
LN8000 nel DTS Xiaomi: IDENTICO al nostro (bat-ovp 4560, bus-ovp 13000, bus-ocp 3750, stesse protezioni
interne disattivate): la sicurezza la fa il gestore software.

## Piano sicuro per Googlebook OS

Principio: tutto quello che non è certo fa tornare alla carica normale di oggi (5 V, 1,5 A).

- **Spento di base.** Parametro del modulo `gbos_pps=0`; si accende a mano solo sul tablet di prova
  (`/sys/module/ln8000_charger/parameters/gbos_pps`). In build solo dopo settimane di prove.
- **Limiti prudenti (prima fase), sotto quelli Xiaomi:**
  VBAT max 4400 mV (Xiaomi 4500, niente FFC), IBAT max 4000 mA (Xiaomi 6000), IBUS max 2000 mA,
  VBUS max 11000 mV, avvio solo con VBAT 3,5–4,30 V, livello < 85%, temperatura batteria 15–40 °C;
  uscita sopra 42 °C o sotto 12 °C.
- **Uscite immediate:** scollegamento, qualunque errore tcpm o rifiuto del caricatore, VBUS fuori da
  [2×VBAT+200, 2×VBAT+800], IBAT che diventa scarica, allarmi/guasti LN8000, letture ADC impossibili,
  `status` del fuel gauge diverso da Charging, sospensione del sistema.
- **Protezioni hardware LN8000:** mantenere bat-ovp 4560 / bus-ovp 13000 / bus-ocp 3750; provare a riattivare
  `vbat-reg` e `tdie-prot` (Xiaomi li tiene spenti: verificare che non scattino a vuoto).
- **Driver:** gestore dentro `ln8000_charger.c` (ha già ADC VBUS/IIN/VBAT e il riferimento a tcpm), parla con
  tcpm solo via la power_supply (online=2, voltage_now, current_now). Togliere l'accensione automatica della
  pompa all'inserimento. Log `ln_info` a ogni cambio di stato per le prove.
- **DTS:** aggiungere `PDO_PPS_APDO(3300, 11000, 3000)` ai sink-pdos (senza toccare i PDO fissi).
- **Prove:** vendor_boot di prova (come `work/test-smbx/`), caricatore PPS ≥ 10 V / 2 A, buon cavo da 3 A,
  batteria 20–30%, parametro acceso a mano, log `dmesg | grep ln8000` + `gbos-charge-log.sh`, temperatura
  controllata; primo giro con IBAT max 2000 mA, poi 3000, poi 4000.

## Utilità

Serve solo con caricatori PPS che arrivano almeno a 10 V / 2 A (es. Samsung 25/45/65 W "Super Fast
Charging", molti GaN recenti). Non serve con caricatori solo a tensioni fisse (es. Nintendo Switch).
