#!/bin/sh
# Copies the shared layout and mud3d host vectors from cairn-js (the source of truth) into tests/vectors, and writes the
# index.txt each directory needs (Lua has no portable directory listing).
set -e
here="$(cd "$(dirname "$0")/.." && pwd)"
src="${1:-$here/../cairn-js/tests/vectors}"
for set in xml-dom xml layout widget; do
  rm -rf "$here/tests/vectors/$set"
  mkdir -p "$here/tests/vectors/$set"
  cp "$src/$set"/*.json "$here/tests/vectors/$set/"
  (cd "$here/tests/vectors/$set" && ls *.json | sort > index.txt)
done
# Only the host script is shared for mud3d: the reader's and renderer's vectors live here, as cairn-js has neither.
cp "$src/mud3d/host.json" "$here/tests/vectors/mud3d/"
echo "vectors synced from $src"
