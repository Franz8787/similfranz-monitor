#!/bin/bash
# Compila ed esegue su macOS i test di logica del cuore (modello, waveform, allarmi, API, registro, scenari).
# I test sono il porting dei core-tests Kotlin (GalaxyTabActive2_Monitor/.../core-tests): tests/Support.m + una Tests*.m per suite,
# ordine in tests/RunTests.m. Quelli solo iPad (aggiornamenti, Sala, sensori a monitor spento) sono in tests/TestsSoloIpad.m.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"; OUT="$ROOT/build/mac"; mkdir -p "$OUT"
# solo file Foundation (niente UIKit): il cuore condiviso tra app, server di prova e test
SRC=(SimulationState SimulationState+Commands SimulationState+Defib SimulationState+State SimulationStateSnapshot SimulationState+Aritmie
     WaveformEngine AlarmManager APIController SFControl SFScenarioStore SFSessionLog LocalHTTPServer SFLog SFUpdate SFNetUpdate
     SFArchive SFWallClock SFLayoutCatalog SFEcgMorphology SFEcg12 SFMonitorNumerics SFRhythmOnset SFFunzioni2211 SFSweep
     SFDeviceFaults SFAedLayoutTexts SFAlarmProfiles SFDrugs SimulationState+Drugs)
FILES=(); for s in "${SRC[@]}"; do FILES+=("$ROOT/src/$s.m"); done
TESTS=("$ROOT/tests/Support.m" "$ROOT/tests/RunTests.m"); for t in "$ROOT"/tests/Tests*.m; do TESTS+=("$t"); done
xcrun clang -fobjc-arc -Wall -Wno-unused-parameter -I"$ROOT/src" -I"$ROOT/tests" -framework Foundation -lz \
  "${FILES[@]}" "${TESTS[@]}" -o "$OUT/run-tests"
xcrun clang -fobjc-arc -Wall -Wno-unused-parameter -I"$ROOT/src" -framework Foundation -lz \
  "${FILES[@]}" "$ROOT/tests/mac-reference-server.m" -o "$OUT/mac-reference-server"
# client di prova del collegamento diretto (per usarlo serve l'iPad vero: build/mac/mac-peer-client <PIN>)
xcrun clang -fobjc-arc -Wall -framework Foundation -framework MultipeerConnectivity \
  "$ROOT/tests/mac-peer-client.m" -o "$OUT/mac-peer-client"
# monitor di prova con collegamento diretto, per provare l'app controller senza l'iPad monitor
xcrun clang -fobjc-arc -Wall -Wno-unused-parameter -I"$ROOT/src" -framework Foundation -framework MultipeerConnectivity -lz \
  "${FILES[@]}" "$ROOT/src/SFPeerLink.m" "$ROOT/tests/mac-peer-server.m" -o "$OUT/mac-peer-server"
"$OUT/run-tests"
# banco di parità iPad/Android (05/12): stessi comandi del controller e della regia (tests/parita/scenari.json) sul cuore iPad,
# confrontati riga per riga con le tracce del cuore Android (riferimento_android.txt.gz, rigenerato da tests/parita/esegui.sh)
# + verifiche fisiologiche (preludio, ROSC, numeri a schermo)
xcrun clang -fobjc-arc -O1 -Wall -Wno-unused-parameter -I"$ROOT/src" -framework Foundation -lz \
  "${FILES[@]}" "$ROOT/tests/parita/parita.m" -o "$OUT/parita"
"$OUT/parita" --verifica "$ROOT/tests/parita/scenari.json" "$ROOT/tests/parita/riferimento_android.txt.gz"
