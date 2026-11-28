#!/usr/bin/env bash
# Compila i moduli SM8150/nabu e il DTB di nabu contro il kernel GKI di mica.
#
#  - sorgente: work/src/ack, ramo "nabu" (commit di mica + port dei driver nabu)
#  - compilatore: Clang r536225 di Google (CRC dei simboli da DWARF: deve essere lo stesso)
#  - config: gki_defconfig + db845c_gki.fragment + nabu_gki.fragment
#  - controllo: le opzioni built-in (=y) devono coincidere con la config estratta dal
#    kernel di mica, altrimenti i moduli non sarebbero compatibili con il suo Image.
#
# Output: work/kernel-nabu/{modules/*.ko, sm8150-xiaomi-nabu.dtb, config, build.log}
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/../.." && pwd)
SRC=$ROOT/work/src/ack
OUT=$ROOT/work/kernel-build
DEST=$ROOT/work/kernel-nabu
CLANG=$ROOT/work/toolchain/clang-r536225/bin
export PATH=$CLANG:$ROOT/work/toolchain/hostbin:$PATH   # hostbin: bc (pacchetto Arch estratto, niente sudo)
# KBUILD_GENDWARFKSYMS_STABLE=1: CRC "stabili" del KMI Android, come il build ufficiale Kleaf.
# Senza, metà dei CRC differiscono da quelli di Google e i moduli vengono rifiutati.
MK=(make -C "$SRC" O="$OUT" ARCH=arm64 LLVM=1 LLVM_IAS=1 KBUILD_GENDWARFKSYMS_STABLE=1 -j"$(nproc)")

git -C "$SRC" checkout -q nabu
mkdir -p "$OUT" "$DEST"
"${MK[@]}" gki_defconfig >/dev/null
"$SRC/scripts/kconfig/merge_config.sh" -m -O "$OUT" "$OUT/.config" \
  "$SRC/arch/arm64/configs/db845c_gki.fragment" "$ROOT/scripts/kernel/nabu_gki.fragment" >/dev/null
"${MK[@]}" olddefconfig >/dev/null

echo "== confronto delle opzioni built-in con il kernel di mica"
python3 -I - "$ROOT/work/kernel/config" "$OUT/.config" <<'EOF'
import re, sys
def load(p):
    d = {}
    for ln in open(p):
        m = re.match(r"^(CONFIG_\w+)=(.*)$", ln)
        if m: d[m.group(1)] = m.group(2)
    return d
mica, ours = load(sys.argv[1]), load(sys.argv[2])
diff = sorted(k for k in set(mica) | set(ours)
              if (mica.get(k) == "y") != (ours.get(k) == "y")
              and not k.startswith(("CONFIG_CC_", "CONFIG_CLANG_", "CONFIG_LD_", "CONFIG_AS_", "CONFIG_RUSTC_", "CONFIG_PAHOLE_", "CONFIG_GCC_")))
for k in diff:
    print(f"  {k}: mica={mica.get(k,'-')} nostro={ours.get(k,'-')}")
print(f"differenze built-in: {len(diff)}")
EOF

for c in PINCTRL_SM8150 SM_GCC_8150 DRM_PANEL_NOVATEK_NT36523 TOUCHSCREEN_NT36523_SPI CHARGER_LN8000 SND_SOC_SM8150 ATH10K_SNOC DRM_MSM SCSI_UFS_QCOM; do
  printf '  %-28s %s\n' "$c" "$(grep -E "^CONFIG_$c=" "$OUT/.config" | cut -d= -f2 || echo NO)"
done

echo "== compilazione (Image serve solo per modpost, si usa quello di Google)"
"${MK[@]}" Image modules qcom/sm8150-xiaomi-nabu.dtb > "$DEST/build.log" 2>&1 || { tail -40 "$DEST/build.log"; exit 1; }
rm -rf "$DEST/modules"; mkdir -p "$DEST/modules"
find "$OUT" -name '*.ko' -exec cp {} "$DEST/modules/" \;
cp "$OUT/arch/arm64/boot/dts/qcom/sm8150-xiaomi-nabu.dtb" "$DEST/"
cp "$OUT/.config" "$DEST/config"
cp "$OUT/Module.symvers" "$DEST/"
echo "moduli: $(ls "$DEST/modules" | wc -l)  dtb: $(stat -c %s "$DEST/sm8150-xiaomi-nabu.dtb") byte"
