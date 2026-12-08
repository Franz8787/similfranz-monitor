#!/bin/bash
# Compila similFranz Controller per iPad (armv7, iOS >= 9.0) senza Xcode:
# Command Line Tools (clang + ld) + iPhoneOS9.3.sdk patchato (condiviso con il Monitor) + ldid.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SDK="${SIMLAB_SDK:-$ROOT/../sdk/theos-sdks/iPhoneOS9.3.sdk}"
BUILD="$ROOT/build"; APP="$BUILD/SimilFranz_Controller.app"; MIN_IOS=9.0
die() { echo "ERRORE: $*" >&2; exit 1; }
# firma ad-hoc: ldid; se ldid resta bloccato (succede quando il controllo di sicurezza del Mac si inceppa) dopo 20 s
# si usa codesign ad-hoc, che scrive anche l'hash SHA-1 letto da iOS 9
sign() {
    ldid -S "$1" & local p=$! i=0
    while kill -0 $p 2>/dev/null && [ $i -lt 40 ]; do sleep 0.5; i=$((i+1)); done
    if kill -0 $p 2>/dev/null; then echo "   ldid bloccato: firma con codesign ad-hoc"; kill -9 $p 2>/dev/null || true; codesign -f -s - "$1" 2>/dev/null; else wait $p; fi
}
[ -d "$SDK" ] || die "SDK non trovato in $SDK"
command -v ldid >/dev/null || die "ldid assente (brew install ldid)"
[ -f "$ROOT/assets/AppIcon76x76.png" ] || "$ROOT/scripts/make-assets.sh"
CFLAGS=(-target armv7-apple-ios$MIN_IOS -isysroot "$SDK" -fobjc-arc -Os -g0
        -Wall -Wno-unused-parameter -Werror=partial-availability -Werror=objc-method-access
        -Werror=incompatible-pointer-types -Werror=implicit-function-declaration -I"$ROOT/src")
FRAMEWORKS=(-framework UIKit -framework Foundation -framework CoreGraphics -framework QuartzCore
            -framework AVFoundation -framework AudioToolbox -framework CoreFoundation -framework MultipeerConnectivity -framework MediaPlayer -lz)
# SOLO PROVE dell'aggiornamento con un clic (vedi src/SFNetUpdate.h): SF_UPDATE_TEST_URL=http://<ip del Mac>:8765 -> server finto
# (tests/finto-github.py del Monitor) e ATS che permette l'HTTP. Mai in una build da distribuire.
if [ -n "${SF_UPDATE_TEST_URL:-}" ]; then
  [[ "$SF_UPDATE_TEST_URL" =~ ^https?://[A-Za-z0-9.-]+(:[0-9]+)?$ ]] || die "SF_UPDATE_TEST_URL non valido"
  CFLAGS+=("-DSF_UPDATE_TEST_URL=\"$SF_UPDATE_TEST_URL\""); echo "== ATTENZIONE: BUILD DI PROVA degli aggiornamenti: NON distribuirla"
fi
rm -rf "$BUILD/obj" "$APP"; mkdir -p "$BUILD/obj" "$APP"
echo "== compilazione ($(xcrun clang --version | head -1))"
for f in "$ROOT"/src/*.m; do echo "   $(basename "$f")"; xcrun clang "${CFLAGS[@]}" -c "$f" -o "$BUILD/obj/$(basename "${f%.m}").o"; done
echo "== link"
xcrun clang -target armv7-apple-ios$MIN_IOS -isysroot "$SDK" -fobjc-arc "${FRAMEWORKS[@]}" "$BUILD"/obj/*.o -o "$APP/SimilFranz_Controller" 2>&1 | grep -v "built for iOS Simulator" || true
[ -f "$APP/SimilFranz_Controller" ] || die "link fallito"
echo "== aiutante di installazione (aggiornamenti dal monitor)"
xcrun clang -target armv7-apple-ios$MIN_IOS -isysroot "$SDK" -Os -Wall -DPKG='"it.simulafranz.controller"' \
  -DDEB='"/var/mobile/Library/Caches/similfranz-aggiornamento-controller.deb"' -DLOG='"/var/mobile/Library/Caches/similfranz-aggiornamento-controller.log"' \
  -DPROC='"SimilFranz_Controller"' -DSCHEME='"simulafranz-controller://"' "$ROOT/helper/aggiorna.c" -o "$BUILD/similfranz-controller-aggiorna" 2>&1 | grep -v "built for iOS Simulator" || true
sign "$BUILD/similfranz-controller-aggiorna"
echo "== bundle"
plutil -convert binary1 -o "$APP/Info.plist" "$ROOT/assets/Info.plist"
# la versione dell'app viene SOLO da "control" (la stessa che vede dpkg): così non possono divergere
APP_VERSION="$(sed -n 's/^Version: //p' "$ROOT/control")"
plutil -replace CFBundleShortVersionString -string "$APP_VERSION" "$APP/Info.plist"
# repository delle versioni pubbliche (GitHub Actions: GITHUB_REPOSITORY); il canale vero lo dice poi il monitor collegato
REPO_SLUG="${SF_UPDATE_REPO:-${GITHUB_REPOSITORY:-}}"
[ -n "$REPO_SLUG" ] && plutil -replace SFUpdateRepo -string "$REPO_SLUG" "$APP/Info.plist"
[ -n "${SF_UPDATE_TEST_URL:-}" ] && plutil -insert NSAppTransportSecurity -json '{"NSAllowsArbitraryLoads":true}' "$APP/Info.plist"
printf 'APPL????' > "$APP/PkgInfo"
cp "$ROOT"/assets/*.png "$APP/"
cp "$ROOT"/assets/*.wav "$APP/" 2>/dev/null || true      # suono della scarica (CtlSound)
echo "== firma ldid"
sign "$APP/SimilFranz_Controller"
lipo -info "$APP/SimilFranz_Controller" | grep -q armv7 || die "binario non armv7"
echo "OK: $APP"
