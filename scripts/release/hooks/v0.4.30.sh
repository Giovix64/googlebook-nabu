#!/usr/bin/env bash
# v0.4.30: panico SError all'accensione dello schermo (cavo USB staccato). pstore: lettura di MDP_TOP in
#  dpu_hw_setup_clk_force_ctrl <- dpu_plane_sspp_update_pipe <- commit del composer. Il DT di sm8150 non aveva il
#  percorso "cpu-cfg" (config NoC -> registri del display) che msm_mdss vota (reg_bus_bw 76800): senza USB e a
#  schermo spento il bus poteva spegnersi. patches/kernel/0061, DTB in work/display-fix/0.4.30 (unica differenza
#  rispetto al DTB in uso: interconnects/interconnect-names di mdss).
#  Registro del kernel per ogni avvio: servizio gbos_kmsglog -> /data/vendor/gbos-kmsg/ (ultimi 5, + pstore).
# Uso: VB_DTB=work/display-fix/0.4.30/sm8150-xiaomi-nabu.dtb PARTS="vendor system_ext product" \
#        scripts/release/patch_release.sh release/googlebook-nabu-v0.4.29NT googlebook-nabu-v0.4.30NT $0
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/../../.." && pwd); D=$1
VER=${GBOS_VER:-0.4.30NT}
G=CL3B.260622.286.R2
case $2 in
  vendor)
    sed -i '/^ro.vendor.gbos.version=/d' "$D/build.prop"; echo "ro.vendor.gbos.version=$VER" >> "$D/build.prop"
    install -m 755 "$ROOT/scripts/debug/gbos-kmsglog.sh" "$D/bin/gbos-kmsglog.sh"
    cat > "$D/etc/init/gbos-kmsglog.rc" <<'EOR'
# Registro del kernel di ogni avvio in /data/vendor/gbos-kmsg (diagnosi dei riavvii improvvisi)
on post-fs-data
    mkdir /data/vendor/gbos-kmsg 0750 root shell

service gbos_kmsglog /vendor/bin/gbos-kmsglog.sh
    class late_start
    user root
    group root
    seclabel u:r:vendor_qti_init_shell:s0
EOR
    chmod 644 "$D/etc/init/gbos-kmsglog.rc" ;;
  system_ext)
    install -m 644 "$ROOT/apps/penstatus/GbosPenStatus.apk" "$D/priv-app/GbosPenStatus/GbosPenStatus.apk"
    sed -i '/^ro.build.display.id=/d' "$D/etc/build.prop"
    echo "ro.build.display.id=Googlebook OS $VER · Xiaomi Pad 5 ($G)" >> "$D/etc/build.prop"
    sed -i -E "s|^(ro.system_ext.build.fingerprint=[^:]+:[^/]+/[^/]+/[0-9]+)[^:]*:|\\1.gbos$VER:|" "$D/etc/build.prop"
    grep -q "^ro.system_ext.build.fingerprint=.*\.gbos$VER:" "$D/etc/build.prop" || { echo "impronta non cambiata"; exit 1; } ;;
  product)
    sed -i '/^ro.build.display.id=/d' "$D/etc/build.prop"
    echo "ro.build.display.id=Googlebook OS $VER · Xiaomi Pad 5 ($G)" >> "$D/etc/build.prop" ;;
esac
