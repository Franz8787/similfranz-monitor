#!/usr/bin/env python3
# Confronto delle tracce del banco di parità: android (riferimento) contro ipad. Stampa per ogni scenario la prima
# divergenza delle righe di stato (N), dei battiti (B/P), dei comandi (C), del registro (L) e lo scarto massimo delle curve (E).
import sys, os
a_dir, i_dir = sys.argv[1], sys.argv[2]
bad = 0
for fn in sorted(os.listdir(a_dir)):
    A = open(os.path.join(a_dir, fn)).read().splitlines()
    try: I = open(os.path.join(i_dir, fn)).read().splitlines()
    except FileNotFoundError: print(f"{fn}: manca su iPad"); bad += 1; continue
    msgs = []
    for tag in "CNBPL":
        a = [l for l in A if l.startswith(tag + " ")]; i = [l for l in I if l.startswith(tag + " ")]
        for k in range(max(len(a), len(i))):
            x = a[k] if k < len(a) else "<fine>"; y = i[k] if k < len(i) else "<fine>"
            if x != y: msgs.append(f"  {tag}#{k}\n    A: {x}\n    I: {y}"); break
    ea = [l.split() for l in A if l.startswith("E ")]; ei = [l.split() for l in I if l.startswith("E ")]
    mx = [0.0] * 4; at = [None] * 4
    for x, y in zip(ea, ei):
        for c in range(4):
            d = abs(float(x[2 + c]) - float(y[2 + c]))
            if d > mx[c]: mx[c] = d; at[c] = x[1]
    tol = [0.02, 0.02, 1.0, 1.0]
    for c, nm in enumerate(["ecg", "pleth", "art", "capno"]):
        if mx[c] > tol[c]: msgs.append(f"  curva {nm}: scarto max {mx[c]:.3f} a t={at[c]}")
    if msgs: bad += 1; print(fn + ":"); print("\n".join(msgs))
print(f"\nscenari diversi: {bad}")
