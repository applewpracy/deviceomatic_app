#!/usr/bin/env bash
# Buduje rdzeń (biblioteka librustdesk z mostem) z przypiętego, niezmienionego RustDeska.
# zbuduj.sh <katalog roboczy> [cechy cargo]   — Linux, macOS, Windows (Git Bash)
set -euo pipefail
tu="$(cd "$(dirname "$0")" && pwd)"
rob="${1:?podaj katalog roboczy}"; cechy="${2:-}"
read -r repo tag sha < <(tr -d "\r" < "$tu/zrodla.lock")    # Git na Windowsie potrafi dodać CR
mkdir -p "$rob"; zr="$rob/zrodla"
if [ "$(git -C "$zr" rev-parse HEAD 2>/dev/null || true)" != "$sha" ]; then
  rm -rf "$zr"
  git -c advice.detachedHead=false clone -q --depth 1 -b "$tag" --recurse-submodules --shallow-submodules "https://github.com/$repo" "$zr"
fi
[ "$(git -C "$zr" rev-parse HEAD)" = "$sha" ] || { echo "BŁĄD: znacznik $tag wskazuje inny commit niż zrodla.lock" >&2; exit 1; }
git -C "$zr" checkout -q -- src/lib.rs
cp "$tu/most.rs" "$zr/src/dom_most.rs"
printf '\nmod dom_most;\n' >> "$zr/src/lib.rs"
[ -z "${TYLKO_ZRODLA:-}" ] || exit 0
cd "$zr"
export CARGO_TARGET_DIR="${CARGO_TARGET_DIR:-$rob/cel}"
export CARGO_PROFILE_RELEASE_PANIC=unwind    # most łapie paniki rdzenia (catch_unwind)
cargo build --locked --release --lib ${cechy:+--features "$cechy"}
ls -la "$CARGO_TARGET_DIR/release/" | grep -iE 'librustdesk\.(so|dylib|dll|lib|dll\.lib)$'
