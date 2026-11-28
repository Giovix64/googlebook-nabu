#!/usr/bin/env python3
"""Cerca nei file ELF arm64 istruzioni che i core di nabu non hanno.

SM8150 = Cortex-A76 + Cortex-A55: ARMv8.2-A con LSE, RDM, CRC, FP16,
DotProd, RCpc (LDAPR), AES/SHA1/SHA2. Tutto il resto qui sotto
genera SIGILL se eseguito davvero su nabu.

Attenzione: la sola presenza non basta a dire che il programma crasha.
Molte librerie (BoringSSL, libyuv, ...) hanno percorsi alternativi scelti
a runtime in base a HWCAP. Ciò che conta è quanto è diffuso: se una
categoria compare in centinaia di binari "normali" vuol dire che il
compilatore è stato lanciato con -march oltre v8.2.

Uso: isa_scan.py DIR [DIR...] [--jobs N] [--top K]
"""
import argparse
import os
import re
import subprocess
from collections import Counter, defaultdict
from concurrent.futures import ProcessPoolExecutor

MATTR = ("+v9.5a,+sve2,+sve2-aes,+sve2-sha3,+sve2-sm4,+sve2-bitperm,+sme2,+mte,+bf16,"
         "+i8mm,+sha3,+sm4,+rand,+ls64,+mops,+cssc,+fp16fml,+lse128,+the,+d128,+gcs")

PAUTH_NON_HINT = {
    "pacia", "pacib", "pacda", "pacdb", "paciza", "pacizb", "pacdza", "pacdzb",
    "autia", "autib", "autda", "autdb", "autiza", "autizb", "autdza", "autdzb",
    "pacga", "xpaci", "xpacd", "retaa", "retab", "braa", "brab", "braaz", "brabz",
    "blraa", "blrab", "blraaz", "blrabz", "ldraa", "ldrab", "eretaa", "eretab",
}
SIMPLE = {
    "v8.3 PAuth (forme non-hint)": PAUTH_NON_HINT,
    "v8.3 JSCVT": {"fjcvtzs"},
    "v8.3 FCMA": {"fcmla", "fcadd"},
    "v8.4 LRCPC2": {"ldapur", "ldapurb", "ldapurh", "ldapursb", "ldapursh", "ldapursw",
                    "stlur", "stlurb", "stlurh"},
    "v8.4 FlagM": {"cfinv", "setf8", "setf16", "rmif", "axflag", "xaflag"},
    "v8.2 FHM (fp16fml, da verificare su A76)": {"fmlal", "fmlal2", "fmlsl", "fmlsl2"},
    "v8.5 FRINTTS": {"frint32x", "frint32z", "frint64x", "frint64z"},
    "v8.5 SB": {"sb"},
    "v8.5 MTE": {"irg", "gmi", "subp", "subps", "stg", "st2g", "stzg", "stz2g", "ldg",
                 "stgp", "addg", "subg", "ldgm", "stgm", "stzgm"},
    "v8.6 BF16": {"bfcvt", "bfcvtn", "bfcvtn2", "bfdot", "bfmmla", "bfmlalb", "bfmlalt"},
    "v8.6 I8MM": {"smmla", "ummla", "usmmla", "usdot", "sudot"},
    "SHA3": {"eor3", "bcax", "rax1", "xar"},
    "SHA512": {"sha512h", "sha512h2", "sha512su0", "sha512su1"},
    "SM3/SM4": {"sm3ss1", "sm3tt1a", "sm3tt1b", "sm3tt2a", "sm3tt2b", "sm3partw1",
                "sm3partw2", "sm4e", "sm4ekey"},
    "v8.7 WFxT": {"wfet", "wfit"},
    "v8.7 LS64": {"ld64b", "st64b", "st64bv", "st64bv0"},
    "v8.9 CSSC": {"ctz"},
}
MOPS_RE = re.compile(r"^(cpyf?[pme]|set[pme]|setg[pme])")
SVE_RE = re.compile(r"\b[zp]\d+\.[bhsdq]\b|\bp\d+/[zm]\b")
GPR_ONLY_RE = re.compile(r"^\s*[wx]\d+, [wx]\d+(, [wx]\d+)?\s*$")
INSN_RE = re.compile(r"^\s*[0-9a-f]+:\s+(\S+)\s*(.*)$")

LOOKUP = {m: cat for cat, ms in SIMPLE.items() for m in ms}


def is_arm64_elf(path):
    try:
        with open(path, "rb") as f:
            h = f.read(20)
    except OSError:
        return False
    return len(h) == 20 and h[:4] == b"\x7fELF" and h[4] == 2 and h[18:20] == b"\xb7\x00"


def scan(path):
    try:
        out = subprocess.run(
            ["llvm-objdump", "-d", "--no-show-raw-insn", f"--mattr={MATTR}", path],
            capture_output=True, text=True, errors="replace", timeout=600).stdout
    except subprocess.TimeoutExpired:
        return path, None
    c = Counter()
    for line in out.splitlines():
        m = INSN_RE.match(line)
        if not m:
            continue
        mn, ops = m.group(1), m.group(2)
        cat = LOOKUP.get(mn)
        if cat:
            c[cat] += 1
        elif MOPS_RE.match(mn):
            c["v8.8 MOPS"] += 1
        elif mn in ("abs", "cnt", "smax", "smin", "umax", "umin") and GPR_ONLY_RE.match(ops):
            c["v8.9 CSSC"] += 1
        elif SVE_RE.search(ops):
            c["SVE/SVE2"] += 1
        elif mn == "mrs" and ("rndr" in ops):
            c["v8.5 RNG"] += 1
    return path, c


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("dirs", nargs="+")
    ap.add_argument("--jobs", type=int, default=os.cpu_count())
    ap.add_argument("--top", type=int, default=15)
    a = ap.parse_args()

    files = []
    for d in a.dirs:
        for root, _, names in os.walk(d):
            for n in names:
                p = os.path.join(root, n)
                if not os.path.islink(p) and os.path.isfile(p) and is_arm64_elf(p):
                    files.append(p)
    print(f"ELF arm64 trovati: {len(files)}")

    totals = Counter()
    per_cat = defaultdict(list)
    failed = []
    with ProcessPoolExecutor(a.jobs) as ex:
        for path, c in ex.map(scan, files, chunksize=4):
            if c is None:
                failed.append(path)
                continue
            for cat, n in c.items():
                totals[cat] += n
                per_cat[cat].append((n, path))

    print("\nCategoria                                   file  istruzioni")
    for cat, n in totals.most_common():
        print(f"{cat:<42} {len(per_cat[cat]):>5}  {n:>10}")
    for cat in totals:
        print(f"\n== {cat}: primi {a.top} file")
        for n, p in sorted(per_cat[cat], reverse=True)[:a.top]:
            print(f"  {n:>8}  {p}")
    if failed:
        print(f"\nTimeout su {len(failed)} file:", *failed[:20], sep="\n  ")


if __name__ == "__main__":
    main()
