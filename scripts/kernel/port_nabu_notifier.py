#!/usr/bin/env python3
"""Porta nel kernel Android il "notifier DRM" di Xiaomi usato da nabu, come MODULO.

Nel ramo nabu/6.14.11 drm_notifier.c è compilato dentro il nucleo DRM (built-in):
il driver DSI di msm annuncia "pannello acceso/spento" e il touch NT36523 si
sospende di conseguenza. Nel GKI il nucleo DRM è quello di Google e non si tocca,
quindi qui diventa drm_notifier.ko (CONFIG_DRM_MI_NOTIFIER), usato da msm.ko e dal touch.

Porta anche dsi_manager.c di nabu: oltre alle notifiche, nel dual-DSI di nabu il
link che fa da "trigger" dei comandi è DSI_1 invece di DSI_0.

Idempotente: se il commit c'è già non fa niente.
"""
import os
import re
import shutil
import subprocess

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
ACK = os.path.join(ROOT, "work/src/ack")
NABU = os.path.join(ROOT, "work/src/nabu-6.14")
MSG = "nabu: drm: notifier Xiaomi come modulo + dsi_manager di nabu (trigger su DSI_1)"


def git(*a):
    return subprocess.run(["git", "-C", ACK, *a], check=True, capture_output=True, text=True).stdout


def a(p):
    return os.path.join(ACK, p)


def n(p):
    return os.path.join(NABU, p)


def main():
    if MSG in git("log", "--format=%s", "-30"):
        print("notifier già portato")
        return
    shutil.copy(n("include/drm/drm_notifier.h"), a("include/drm/drm_notifier.h"))
    src = open(n("drivers/gpu/drm/drm_notifier.c")).read()
    if "MODULE_LICENSE" not in src:
        src = src.replace("#include <linux/notifier.h>", "#include <linux/module.h>\n#include <linux/notifier.h>", 1)
        src += '\nMODULE_DESCRIPTION("Xiaomi DRM blank notifier (nabu)");\nMODULE_LICENSE("GPL");\n'
    open(a("drivers/gpu/drm/drm_notifier.c"), "w").write(src)

    k = a("drivers/gpu/drm/Kconfig")
    s = open(k).read()
    if "config DRM_MI_NOTIFIER" not in s:
        s = s.replace("config DRM_DEBUG_MM", (
            "config DRM_MI_NOTIFIER\n"
            "\ttristate \"Xiaomi DRM blank notifier (Xiaomi Pad 5)\"\n"
            "\thelp\n"
            "\t  Catena di notifiche pannello acceso/spento usata dal touch NT36523 di nabu.\n\n"
            "config DRM_DEBUG_MM"), 1)
        open(k, "w").write(s)
    with open(a("drivers/gpu/drm/Makefile"), "a") as f:
        f.write("obj-$(CONFIG_DRM_MI_NOTIFIER) += drm_notifier.o\n")

    k = a("drivers/gpu/drm/msm/Kconfig")
    s = open(k).read()
    s = re.sub(r"(config DRM_MSM\n\ttristate [^\n]*\n)", r"\1\tselect DRM_MI_NOTIFIER\n", s, count=1)
    open(k, "w").write(s)
    shutil.copy(n("drivers/gpu/drm/msm/dsi/dsi_manager.c"), a("drivers/gpu/drm/msm/dsi/dsi_manager.c"))

    k = a("drivers/input/touchscreen/nt36523/Kconfig")
    s = open(k).read()
    if "DRM_MI_NOTIFIER" not in s:
        s = re.sub(r"(config TOUCHSCREEN_NT36523_SPI\n\t(?:tristate|bool)[^\n]*\n)", r"\1\tselect DRM_MI_NOTIFIER\n", s, count=1)
        open(k, "w").write(s)

    # il GKI non ha CONFIG_FB: il campo drm_notif dell'header va dichiarato anche solo con CONFIG_DRM
    h = a("drivers/input/touchscreen/nt36523/nt36xxx.h")
    s = open(h).read().replace("#if defined(CONFIG_FB)\n", "#if defined(CONFIG_FB) || defined(CONFIG_DRM)\n", 1)
    open(h, "w").write(s)

    git("add", "-A")
    git("-c", "user.name=gbos-nabu", "-c", "user.email=gbos-nabu@localhost", "commit", "-q", "-m", MSG)
    print(git("log", "--oneline", "-1").strip())
    print(git("show", "--stat", "--format=", "HEAD").strip())


if __name__ == "__main__":
    main()
