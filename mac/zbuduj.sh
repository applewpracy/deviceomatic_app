#!/usr/bin/env bash
# Buduje Deviceomatic.app (Apple Silicon) z podpisem lokalnym. Wymaga: Xcode, Rust 1.81, Go 1.27, cmake, nasm, vcpkg.
# VCPKG_ROOT=<vcpkg z silniki.json> mac/zbuduj.sh <katalog roboczy>
set -euo pipefail
repo="$(cd "$(dirname "$0")/.." && pwd)"; rob="${1:?podaj katalog roboczy}"; : "${VCPKG_ROOT:?ustaw VCPKG_ROOT}"
export MACOSX_DEPLOYMENT_TARGET=14.0   # jak LSMinimumSystemVersion; kodeki: mac/triplety
# Wszystkie wersje minimalne w pliku (biblioteka .a ma ich wiele) muszą być ≤ 14.
stary_system() {
  local f m
  for f in "$@"; do
    m="$(otool -l "$f" | awk '$1=="minos"{print int($2)}' | sort -n | tail -1)"
    [ -n "$m" ] && [ "$m" -le 14 ] || { echo "BŁĄD: $f wymaga macOS ${m:-?} (dla kodeków: usuń $VCPKG_ROOT/installed i zbuduj ponownie)" >&2; exit 1; }
  done
}
mkdir -p "$rob" "$repo/mac/wynik"
TYLKO_ZRODLA=1 "$repo/rdzen/zbuduj.sh" "$rob"
"$VCPKG_ROOT/vcpkg" install --classic --triplet arm64-osx --host-triplet arm64-osx \
  --overlay-ports="$rob/zrodla/res/vcpkg" --overlay-triplets="$repo/mac/triplety" aom libvpx libyuv libjpeg-turbo opus
stary_system "$VCPKG_ROOT/installed/arm64-osx/lib/"*.a
CARGO_TARGET_DIR="$rob/cel" "$repo/rdzen/zbuduj.sh" "$rob"
cp "$rob/cel/release/liblibrustdesk.dylib" "$repo/mac/wynik/"
install_name_tool -id @rpath/liblibrustdesk.dylib "$repo/mac/wynik/liblibrustdesk.dylib"
(cd "$repo/lacznik" && CGO_ENABLED=0 GOOS=darwin GOARCH=arm64 go build -trimpath -ldflags='-s -w' -o "$repo/mac/wynik/lacznik" .)
cd "$repo/mac" && swift build -c release
# Składanie i podpis poza nazwą .app: w folderze z synchronizacją macOS dopisuje do .app atrybuty, których codesign nie przyjmuje.
A=wynik/paczka; G=wynik/Deviceomatic.app; rm -rf "$A" "$G"; mkdir -p "$A/Contents/"{MacOS,Frameworks,Helpers}
cp .build/release/Deviceomatic "$A/Contents/MacOS/"; cp wynik/liblibrustdesk.dylib "$A/Contents/Frameworks/"; cp wynik/lacznik "$A/Contents/Helpers/"
cp Info.plist "$A/Contents/"
stary_system "$A/Contents/"{MacOS,Frameworks,Helpers}/*
xattr -cr "$A"
codesign --force --deep -s "${PODPIS:--}" "$A"
codesign --verify --deep --strict "$A"
mv "$A" "$G"
echo "$repo/mac/$G"
