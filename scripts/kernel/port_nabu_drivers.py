#!/usr/bin/env python3
"""Porta nel kernel Android (ACK android16-6.12) i driver di nabu che esistono solo
nel ramo comunitario nabu/6.14.11, e il device tree. Lavora su un ramo git "nabu"
dentro work/src/ack, un commit per driver, così ogni modifica è leggibile e annullabile.

Uso: port_nabu_drivers.py
"""
import os
import re
import shutil
import subprocess

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
ACK = os.path.join(ROOT, "work/src/ack")
NABU = os.path.join(ROOT, "work/src/nabu-6.14")


def git(*a):
    return subprocess.run(["git", "-C", ACK, *a], check=True, capture_output=True, text=True).stdout


def commit(msg):
    git("add", "-A")
    if git("status", "--porcelain").strip():
        git("-c", "user.name=gbos-nabu", "-c", "user.email=gbos-nabu@localhost", "commit", "-q", "-m", msg)
        print("  commit:", msg)


def kconfig_block(path, sym):
    """Estrae il blocco 'config SYM' (fino al prossimo config/menu/endmenu/source)."""
    lines = open(path).read().splitlines()
    out, inside = [], False
    for ln in lines:
        if re.match(rf"^\s*config {sym}\s*$", ln):
            inside = True
        elif inside and re.match(r"^\s*(config|menuconfig|menu|endmenu|if|endif|source|choice|endchoice)\b", ln):
            break
        if inside:
            out.append(ln)
    assert out, f"{sym} non trovato in {path}"
    return "\n".join(out).rstrip() + "\n"


def insert_before_last(path, marker_regex, text):
    """Inserisce text prima dell'ultima riga che corrisponde a marker_regex (es. 'endmenu')."""
    s = open(path).read().splitlines(keepends=True)
    idx = max(i for i, ln in enumerate(s) if re.match(marker_regex, ln))
    s.insert(idx, text + ("\n" if not text.endswith("\n") else ""))
    open(path, "w").write("".join(s))


def append(path, text):
    with open(path, "a") as f:
        f.write(text)


def a(p):
    return os.path.join(ACK, p)


def n(p):
    return os.path.join(NABU, p)


def main():
    branches = git("branch", "--list", "nabu")
    if branches.strip():
        git("checkout", "-q", "nabu")
        print("ramo nabu già esistente: niente da fare (cancellalo per rifare il port)")
        return
    git("checkout", "-q", "-b", "nabu")

    # 1) pannello: driver esistente + variante CSOT di nabu
    shutil.copy(n("drivers/gpu/drm/panel/panel-novatek-nt36523.c"),
                a("drivers/gpu/drm/panel/panel-novatek-nt36523.c"))
    commit("nabu: drm/panel: nt36523: variante xiaomi,nabu-csot-nt36523 (da nabu/6.14.11)")

    # 2) touch NT36523 via SPI (driver vendor Novatek)
    shutil.copytree(n("drivers/input/touchscreen/nt36523"), a("drivers/input/touchscreen/nt36523"))
    insert_before_last(a("drivers/input/touchscreen/Kconfig"), r"^endif",
                       'source "drivers/input/touchscreen/nt36523/Kconfig"\n')
    append(a("drivers/input/touchscreen/Makefile"), "obj-y\t+= nt36523/\n")
    commit("nabu: input: touchscreen: Novatek NT36523 SPI (da nabu/6.14.11)")

    # 3) caricatore LN8000
    shutil.copy(n("drivers/power/supply/ln8000_charger.c"), a("drivers/power/supply/ln8000_charger.c"))
    for h in ("ln8000_charger.h",):
        if os.path.exists(n(f"drivers/power/supply/{h}")):
            shutil.copy(n(f"drivers/power/supply/{h}"), a(f"drivers/power/supply/{h}"))
    insert_before_last(a("drivers/power/supply/Kconfig"), r"^endif",
                       kconfig_block(n("drivers/power/supply/Kconfig"), "CHARGER_LN8000") + "\n")
    mk = [ln for ln in open(n("drivers/power/supply/Makefile")) if "LN8000" in ln]
    append(a("drivers/power/supply/Makefile"), "".join(mk))
    commit("nabu: power: supply: caricatore LionSemi LN8000 (da nabu/6.14.11)")

    # 4) scheda audio SM8150 (machine driver ASoC)
    shutil.copy(n("sound/soc/qcom/sm8150.c"), a("sound/soc/qcom/sm8150.c"))
    insert_before_last(a("sound/soc/qcom/Kconfig"), r"^endif",
                       kconfig_block(n("sound/soc/qcom/Kconfig"), "SND_SOC_SM8150") + "\n")
    mk = [ln for ln in open(n("sound/soc/qcom/Makefile")) if re.search(r"sm8150", ln, re.I)]
    append(a("sound/soc/qcom/Makefile"), "".join(mk))
    commit("nabu: ASoC: qcom: scheda audio SM8150 (da nabu/6.14.11)")

    # 5) SCM: nabu nella lista delle macchine con QSEECOM
    p = a("drivers/firmware/qcom/qcom_scm.c")
    s = open(p).read()
    if '"xiaomi,nabu"' not in s:
        s = s.replace('\t{ .compatible = "qcom,x1e80100-qcp" },\n',
                      '\t{ .compatible = "qcom,x1e80100-qcp" },\n\t{ .compatible = "xiaomi,nabu" },\n', 1)
        open(p, "w").write(s)
    commit("nabu: firmware: qcom: scm: abilita QSEECOM su xiaomi,nabu")

    # 6) device tree: sm8150.dtsi e nabu dal ramo 6.14 (con gli include che servono)
    dts_dir = "arch/arm64/boot/dts/qcom"
    for f in ("sm8150-xiaomi-nabu.dts", "sm8150.dtsi"):
        shutil.copy(n(f"{dts_dir}/{f}"), a(f"{dts_dir}/{f}"))
    inc = set(re.findall(r'#include\s+[<"]([^>"]+)[>"]', open(n(f"{dts_dir}/sm8150-xiaomi-nabu.dts")).read()
                         + open(n(f"{dts_dir}/sm8150.dtsi")).read()))
    for i in sorted(inc):
        for base in (dts_dir, "include", "scripts/dtc/include-prefixes"):
            src = n(os.path.join(base, i))
            if os.path.isfile(src) and not os.path.exists(a(os.path.join(base, i))):
                os.makedirs(os.path.dirname(a(os.path.join(base, i))), exist_ok=True)
                shutil.copy(src, a(os.path.join(base, i)))
                print("  include aggiunto:", os.path.join(base, i))
    mk = a(f"{dts_dir}/Makefile")
    if "sm8150-xiaomi-nabu.dtb" not in open(mk).read():
        append(mk, "dtb-$(CONFIG_ARCH_QCOM)\t+= sm8150-xiaomi-nabu.dtb\n")
    commit("nabu: arm64: dts: qcom: sm8150-xiaomi-nabu (da nabu/6.14.11)")
    print(git("log", "--oneline", "-8"))


if __name__ == "__main__":
    main()
