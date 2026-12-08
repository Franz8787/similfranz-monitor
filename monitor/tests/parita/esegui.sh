#!/bin/bash
# Banco di parità iPad/Android: esegue gli stessi scenari (scenari.json) sul cuore ObjC (iPad) e sul cuore Kotlin (Android,
# riferimento) e confronta le tracce. Uso: tests/parita/esegui.sh [cartella di uscita] (di serie: build/parita)
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"; HERE="$ROOT/tests/parita"
OUT="${1:-$ROOT/build/parita}"; mkdir -p "$OUT"
AND="$(cd "$ROOT/../../GalaxyTabActive2_Monitor" && pwd)"
SRC=(SimulationState SimulationState+Commands SimulationState+Defib SimulationState+State SimulationStateSnapshot SimulationState+Aritmie
     WaveformEngine AlarmManager APIController SFControl SFScenarioStore SFSessionLog LocalHTTPServer SFLog SFUpdate
     SFArchive SFWallClock SFLayoutCatalog SFEcgMorphology SFEcg12 SFMonitorNumerics SFRhythmOnset SFFunzioni2211 SFSweep
     SFDeviceFaults SFAedLayoutTexts)
FILES=(); for s in "${SRC[@]}"; do FILES+=("$ROOT/src/$s.m"); done
xcrun clang -fobjc-arc -O1 -Wall -Wno-unused-parameter -I"$ROOT/src" -framework Foundation -lz "${FILES[@]}" "$HERE/parita.m" -o "$OUT/parita"
rm -rf "$OUT/ipad" "$OUT/android"
"$OUT/parita" "$HERE/scenari.json" "$OUT/ipad"
SF_PARITA="$HERE/scenari.json|$OUT/android" "$AND/scripts/gradle.sh" :core-tests:run
python3 "$HERE/confronta.py" "$OUT/android" "$OUT/ipad"
# riferimento per scripts/test-mac.sh (righe C/N/B/P/L del cuore Android, senza le curve)
( cd "$OUT/android" && for f in *.txt; do echo "=== ${f%.txt}"; grep -v '^E ' "$f"; done ) | gzip -n -9 > "$HERE/riferimento_android.txt.gz"
"$OUT/parita" --verifica "$HERE/scenari.json" "$HERE/riferimento_android.txt.gz"
