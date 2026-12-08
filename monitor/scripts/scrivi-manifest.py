#!/usr/bin/env python3
"""Scrive latest.json (aggiornamento con un clic, vedi src/SFNetUpdate.h) per i .deb di una cartella.

Uso: scrivi-manifest.py <cartella con i .deb> --repo utente/repository --edition pubblica|privata
                         [--release 0.16.0] [--note file.txt] [--min-ios 9.0] [--out latest.json]

Per ogni .deb di similFranz (monitor, controller, pocket) legge dal pacchetto stesso nome, versione, architettura ed
edizione, calcola SHA-256 e dimensione. Controlla che il monitor sia dell'edizione indicata (la pubblica e la privata non
si incrociano mai). Solo libreria standard di Python: gira sul Mac e su GitHub Actions.
"""
import argparse, datetime, gzip, hashlib, io, json, lzma, os, re, sys, tarfile

APPS = {"it.simulafranz.monitor": "monitor", "it.simulafranz.controller": "controller", "it.simulafranz.pocket": "pocket"}


def control_fields(path):
    data = open(path, "rb").read()
    if not data.startswith(b"!<arch>\n"):
        raise SystemExit(f"{path}: non è un .deb")
    pos = 8
    while pos + 60 <= len(data):
        name = data[pos:pos + 16].decode().strip().rstrip("/")
        size = int(data[pos + 48:pos + 58].decode().strip())
        body = data[pos + 60:pos + 60 + size]
        if name.startswith("control.tar"):
            raw = gzip.decompress(body) if name.endswith(".gz") else lzma.decompress(body) if name.endswith((".xz", ".lzma")) else body
            with tarfile.open(fileobj=io.BytesIO(raw)) as t:
                for m in t.getmembers():
                    if m.name in ("./control", "control"):
                        text = t.extractfile(m).read().decode()
                        return dict(l.split(": ", 1) for l in text.splitlines() if ": " in l and not l.startswith(" "))
        pos += 60 + size + (size % 2)
    raise SystemExit(f"{path}: manca il file control")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("cartella")
    ap.add_argument("--repo", required=True)
    ap.add_argument("--edition", required=True, choices=["pubblica", "privata"])
    ap.add_argument("--release")
    ap.add_argument("--note", help="file di testo con le novità (italiano)")
    ap.add_argument("--min-ios", default="9.0")
    ap.add_argument("--out")
    a = ap.parse_args()
    if not re.fullmatch(r"[A-Za-z0-9-]{1,39}/[A-Za-z0-9._-]{1,100}", a.repo):
        raise SystemExit("--repo deve essere utente/repository")
    notes = open(a.note, encoding="utf-8").read().strip() if a.note and os.path.exists(a.note) else ""
    if len(notes) > 1500:
        notes = notes[:1500].rsplit("\n", 1)[0] + "\n…"
    apps = {}
    for f in sorted(os.listdir(a.cartella)):
        if not f.endswith(".deb"):
            continue
        p = os.path.join(a.cartella, f)
        c = control_fields(p)
        app = APPS.get(c.get("Package", ""))
        if not app:
            continue
        if c.get("Architecture") != "iphoneos-arm":
            raise SystemExit(f"{f}: architettura {c.get('Architecture')}")
        expected = f"{c['Package']}_{c['Version']}_iphoneos-arm.deb"
        if f != expected:
            raise SystemExit(f"{f}: il nome deve essere {expected}")
        ed = c.get("X-SimilFranz-Edizione", "pubblica" if app == "monitor" else None)
        if ed and ed != a.edition:
            raise SystemExit(f"{f}: è dell'edizione {ed}, il manifest è per l'edizione {a.edition}. Le edizioni non si mescolano.")
        if app in apps:
            raise SystemExit(f"due pacchetti per {app}")
        b = open(p, "rb").read()
        tag = "v" + (a.release or "")
        apps[app] = {
            "package": c["Package"], "version": c["Version"], "file": f,
            "url": f"https://github.com/{a.repo}/releases/download/{tag}/{f}",
            "sha256": hashlib.sha256(b).hexdigest(), "size": len(b), "min_ios": a.min_ios,
            "notes": notes,
        }
    if "monitor" not in apps:
        raise SystemExit("manca il pacchetto del monitor")
    release = a.release or apps["monitor"]["version"]
    for v in apps.values():
        v["url"] = f"https://github.com/{a.repo}/releases/download/v{release}/{v['file']}"
    m = {"schema": 1, "edition": a.edition, "release": release, "repo": a.repo,
         "published": datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"), "apps": apps}
    out = a.out or os.path.join(a.cartella, "latest.json")
    with open(out, "w", encoding="utf-8") as fh:
        json.dump(m, fh, ensure_ascii=False, indent=1)
        fh.write("\n")
    for k, v in apps.items():
        print(f"  {k:<10} {v['version']:<8} {v['size']:>9} byte  sha256 {v['sha256'][:16]}…")
    print(out)


if __name__ == "__main__":
    main()
