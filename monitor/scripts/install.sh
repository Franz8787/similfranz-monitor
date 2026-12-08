#!/bin/bash
# Installa sull'iPad monitor l'ultimo pacchetto in dist/ (via USB) e apre l'app.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"; S="$ROOT/scripts"
DEB="$(ls -t "$ROOT"/dist/it.simulafranz.monitor_*_iphoneos-arm.deb 2>/dev/null | head -1)"
[ -f "$DEB" ] || { echo "ERRORE: nessun .deb in dist/ (scaricalo dalle Releases oppure: scripts/build.sh && scripts/package.sh)" >&2; exit 1; }
"$S/ssh.sh" true || { echo "ERRORE: l'iPad non risponde. È collegato e sbloccato? Hai installato la chiave con scripts/installa-chiave.sh?" >&2; exit 1; }
"$S/ssh.sh" 'cat > /var/root/similfranz.deb' < "$DEB"
"$S/ssh.sh" 'killall SimulaFranz_Monitor 2>/dev/null; dpkg -i /var/root/similfranz.deb >/dev/null && rm -f /var/root/similfranz.deb && dpkg -s it.simulafranz.monitor | grep -E "^(Status|Version)"; cd /; su mobile -c "uiopen simulafranz-monitor://" 2>/dev/null; true'
echo "OK: installato $(basename "$DEB")"

# ---- tasto Home = SCARICA (facoltativo) ----
# Il modulo è già nel pacchetto del monitor; per entrare in SpringBoard serve Cydia Substrate (di Jay Freeman, «saurik»).
# Si scarica dal suo sito (apt.saurik.com), non dal nostro: controlliamo l'impronta SHA-256 prima di installarlo.
if ! "$S/ssh.sh" 'test -e /Library/Frameworks/CydiaSubstrate.framework/CydiaSubstrate'; then
  SCELTA="${SIMILFRANZ_SUBSTRATE:-}"
  if [ -z "$SCELTA" ] && [ -t 0 ]; then
    echo
    echo "Tasto Home = SCARICA: il tasto Home fisico dell'iPad diventa il tasto di scarica del defibrillatore"
    echo "(solo con il monitor a schermo; tre pressioni rapide = Home normale). Serve Cydia Substrate."
    read -r -p "Lo installo adesso? [s/N] " SCELTA
  fi
  case "$SCELTA" in
    s|S|si|sì|SI)
      TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
      for p in "mobilesubstrate_0.9.6301_iphoneos-arm.deb 8dc91a066f088632409fecf65613831b8d6802e3b799f2dc87563c3ea2ed06ca" \
               "com.saurik.substrate.safemode_0.9.6001_iphoneos-arm.deb 86515cb9f6832247dbeae8427b996099dc8759bb1ef1d719c293123f2f531ee1"; do
        set -- $p
        curl -fsSL "https://apt.saurik.com/debs/$1" -o "$TMP/$1" || { echo "ERRORE: download di $1 non riuscito" >&2; exit 1; }
        H="$( (shasum -a 256 "$TMP/$1" 2>/dev/null || sha256sum "$TMP/$1") | cut -c1-64)"
        [ "$H" = "$2" ] || { echo "ERRORE: $1 ha un'impronta diversa da quella attesa: non lo installo" >&2; exit 1; }
        "$S/ssh.sh" "cat > /var/root/$1" < "$TMP/$1"
      done
      "$S/ssh.sh" 'cd /var/root && dpkg -i mobilesubstrate_0.9.6301_iphoneos-arm.deb com.saurik.substrate.safemode_0.9.6001_iphoneos-arm.deb >/dev/null && rm -f mobilesubstrate_*.deb com.saurik.substrate.safemode_*.deb && killall -9 SpringBoard; true'
      echo "OK: tasto Home = SCARICA attivo (SpringBoard riavviato: sblocca l'iPad e riapri il monitor se serve)";;
    *) echo "Tasto Home = SCARICA non attivo. Per attivarlo più avanti: SIMILFRANZ_SUBSTRATE=si ./aggiorna.sh monitor";;
  esac
fi
