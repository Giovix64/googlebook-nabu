# Proposta (NON in nessuna build): limite d'ingresso del caricatore = corrente dichiarata dalla sorgente USB-C

`qcom_smbx-typec-source-current.diff` (su `drivers/power/supply/qcom_smbx.c`): con i caricatori USB-C rilevati come
SDP il limite (ICL) resta 1,5 A; la modifica legge `current_max` della power supply tcpm
(`tcpm-source-psy-c440000.spmi:pmic@2:typec@1500`, Rp 1,5/3 A o contratto PD) e alza l'ICL fino a quel valore
(max 3 A), ricalcolando quando tcpm cambia (power_supply notifier).

Misure sul tablet di Gio (6/12/2026, caricatore USB-C con cavo di bassa qualità, usb_type `[C]`, Rp 3 A, niente PD):
- originale: ICL 1,5 A, VBUS 4,55 V, ingresso ~0,3 A, batteria in carica lenta (+0,25-0,33 A);
- con la modifica: ICL ~2,3 A, VBUS **4,21 V**, batteria in **scarica** (fino a -1,4 A).
Con un cavo/caricatore debole il limite più alto fa crollare VBUS e carica meno: prima di usarla serve capire la
risposta al collasso (AICL, soglie USBIN_5V_AICL_THRESHOLD_CFG/USBIN_CONT_AICL_THRESHOLD_CFG = 0x3 non documentate)
e provarla con un cavo buono. Un altro utente sta lavorando alla batteria: coordinarsi.
