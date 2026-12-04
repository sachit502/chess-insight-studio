#!/usr/bin/env bash
set -euo pipefail
root=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)
web="$root/native/chess_lens/build/web"
test -f "$web/index.html"
test -f "$web/engine/stockfish-19-lite-single.wasm"
staging=$(mktemp -d /tmp/chesslens-windows.XXXXXX)
trap 'rm -rf "$staging"' EXIT
cp "$root/native/desktop/main.cjs" "$root/native/desktop/asset-server.cjs" "$staging/"
printf '{"name":"chesslens","version":"1.0.0","main":"main.cjs"}\n' > "$staging/package.json"
cp "$root/native/desktop/chesslens.ico" "$staging/"
cp -r "$web" "$staging/web"
# main.cjs and web must share the same directory, including inside an ASAR.
bunx --package @electron/packager electron-packager "$staging" ChessLens \
  --platform=win32 --arch=x64 --electron-version=33.4.11 --asar \
  --icon="$root/native/desktop/chesslens.ico" --out="$root/native/desktop/out" --overwrite