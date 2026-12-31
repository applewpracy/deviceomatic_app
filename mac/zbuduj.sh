#!/usr/bin/env bash
# Buduje Deviceomatic.app (Apple Silicon) z podpisem lokalnym. Wymaga: Xcode, Rust 1.81, Go 1.27, cmake, nasm, vcpkg.
# VCPKG_ROOT=<vcpkg z silniki.json> mac/zbuduj.sh <katalog roboczy>
set -euo pipefail
repo="$(cd "$(dirname "$0")/.." && pwd)"; rob="${1:?podaj katalog roboczy}"; : "${VCPKG_ROOT:?ustaw VCPKG_ROOT}"
mkdir -p "$rob" "$repo/mac/wynik"
TYLKO_ZRODLA=1 "$repo/rdzen/zbuduj.sh" "$rob"
"$VCPKG_ROOT/vcpkg" install --classic --triplet arm64-osx --host-triplet arm64-osx \
  --overlay-ports="$rob/zrodla/res/vcpkg" --overlay-triplets="$rob/zrodla/res/vcpkg-triplets" aom libvpx libyuv libjpeg-turbo opus
CARGO_TARGET_DIR="$rob/cel" "$repo/rdzen/zbuduj.sh" "$rob"
cp "$rob/cel/release/liblibrustdesk.dylib" "$repo/mac/wynik/"
install_name_tool -id @rpath/liblibrustdesk.dylib "$repo/mac/wynik/liblibrustdesk.dylib"
(cd "$repo/lacznik" && CGO_ENABLED=0 GOOS=darwin GOARCH=arm64 go build -trimpath -ldflags='-s -w' -o "$repo/mac/wynik/lacznik" .)
cd "$repo/mac" && swift build -c release
A=wynik/Deviceomatic.app; rm -rf "$A"; mkdir -p "$A/Contents/"{MacOS,Frameworks,Helpers}
cp .build/release/Deviceomatic "$A/Contents/MacOS/"; cp wynik/liblibrustdesk.dylib "$A/Contents/Frameworks/"; cp wynik/lacznik "$A/Contents/Helpers/"
cp Info.plist "$A/Contents/"
codesign --force --deep -s "${PODPIS:--}" "$A" && codesign --verify --deep "$A" && echo "$repo/mac/$A"
