#!/bin/sh
# Copies the shared layout vectors from cairn-js (the source of truth) into tests/vectors, and writes the
# index.txt each directory needs (Lua has no portable directory listing).
set -e
here="$(cd "$(dirname "$0")/.." && pwd)"
src="${1:-$here/../cairn-js/tests/vectors}"
for set in xml-dom xml layout; do
  rm -rf "$here/tests/vectors/$set"
  mkdir -p "$here/tests/vectors/$set"
  cp "$src/$set"/*.json "$here/tests/vectors/$set/"
  (cd "$here/tests/vectors/$set" && ls *.json | sort > index.txt)
done
echo "vectors synced from $src"
