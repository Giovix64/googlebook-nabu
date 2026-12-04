Immagini dello slot di avvio copiate dal Pad 5 funzionante (slot b) e messe in ogni pacchetto OTA, così il
nuovo slot ha le stesse di quello attuale: `vbmeta.img`, `vbmeta_system.img` (128 KiB, flag 0).
`dtbo` invece è vuoto (l'installer lo cancella): make_ota.sh crea 32 MiB di zeri.
