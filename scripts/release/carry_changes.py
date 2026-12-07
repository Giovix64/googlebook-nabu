#!/usr/bin/env python3
"""Riporta le modifiche della ROM su una nuova build Google (rebase senza riapplicare gli hook uno per uno).

Uso: carry_changes.py <google vecchio> <meta> <nostra> <meta> <google nuovo> <meta> <meta di uscita>
  Ogni albero è un'immagine EROFS estratta (fsck.erofs --extract), ogni meta il JSON di erofs_meta.py.
  Modifiche = differenze fra Google vecchio e nostra (file aggiunti, cambiati, tolti; permessi ed etichette).
  Vengono applicate all'albero di Google nuovo (modificato sul posto); il meta di uscita è quello per build_erofs.
  Se Google ha cambiato anche lui un file che abbiamo modificato:
    - file .prop: si riportano le nostre righe aggiunte/tolte sul file nuovo di Google
    - altrimenti: conflitto, vince la nostra versione e lo si segnala (da controllare a mano).
"""
import json, os, shutil, sys


def walk(root):
    out = {}
    for d, dirs, files in os.walk(root):
        rel = "/" + os.path.relpath(d, root) if d != root else "/"
        out[rel] = "d"
        for n in files + [x for x in dirs if os.path.islink(os.path.join(d, x))]:
            r = rel.rstrip("/") + "/" + n
            out[r] = "l" if os.path.islink(os.path.join(d, n)) else "f"
    return out


def content(root, rel, kind):
    p = root + rel
    if kind == "l": return ("l", os.readlink(p))
    if kind == "f": return ("f", open(p, "rb").read())
    return ("d", None)


def metakey(m, rel):
    e = m.get(rel)
    return None if e is None else (e["uid"], e["gid"], e["mode"], tuple(sorted(e["xattrs"].items())))


def main():
    g0, m0, us, mu, g1, m1, outmeta = sys.argv[1:8]
    m0, mu, m1 = (json.load(open(x)) for x in (m0, mu, m1))
    t0, tu, t1 = walk(g0), walk(us), walk(g1)
    merged = dict(m1)
    changed = removed = added = props = 0
    conflicts = []
    # tolti da noi
    for rel in sorted(set(t0) - set(tu), key=len, reverse=True):
        if rel in t1:
            p = g1 + rel
            if t1[rel] == "d" and not os.path.islink(p): shutil.rmtree(p)
            else: os.remove(p)
            merged.pop(rel, None)
            for k in [k for k in merged if k.startswith(rel + "/")]: merged.pop(k)
            removed += 1
    # aggiunti o cambiati da noi
    for rel in sorted(tu, key=len):
        kind = tu[rel]
        ours = content(us, rel, kind)
        if rel in t0 and content(g0, rel, t0[rel]) == ours and metakey(m0, rel) == metakey(mu, rel):
            continue                                   # uguale a Google vecchio: non è una nostra modifica
        new_is_old = rel in t0 and rel in t1 and content(g0, rel, t0[rel]) == content(g1, rel, t1[rel])
        dst = g1 + rel
        if kind == "d":
            os.makedirs(dst, exist_ok=True)
        elif rel in t0 and rel in t1 and not new_is_old and kind == "f" and t1[rel] == "f":
            if rel.endswith(".prop"):                  # Google ha cambiato il .prop: righe nostre sul file nuovo
                old = open(g0 + rel, "rb").read().split(b"\n"); mine = ours[1].split(b"\n")
                new = open(dst, "rb").read().split(b"\n")
                gone = set(old) - set(mine)
                extra = [l for l in mine if l not in set(old)]
                keys = {l.split(b"=", 1)[0] for l in extra if b"=" in l and not l.startswith(b"#")}
                res = [l for l in new if l not in gone and not (b"=" in l and l.split(b"=", 1)[0] in keys)] + extra
                open(dst, "wb").write(b"\n".join(res)); props += 1
            else:
                conflicts.append(rel); open(dst, "wb").write(ours[1])
        else:
            if os.path.lexists(dst):
                if os.path.isdir(dst) and not os.path.islink(dst): shutil.rmtree(dst)
                else: os.remove(dst)
            os.makedirs(os.path.dirname(dst), exist_ok=True)
            if kind == "l": os.symlink(ours[1], dst)
            else: shutil.copy2(us + rel, dst)
            if rel in t0: changed += 1
            else: added += 1
        if rel in mu: merged[rel] = mu[rel]
    json.dump(merged, open(outmeta, "w"))
    print(f"  aggiunti {added}, cambiati {changed}, tolti {removed}, .prop uniti {props}, conflitti {len(conflicts)}")
    for c in conflicts: print("  CONFLITTO (tenuta la nostra):", c)


if __name__ == "__main__":
    main()
