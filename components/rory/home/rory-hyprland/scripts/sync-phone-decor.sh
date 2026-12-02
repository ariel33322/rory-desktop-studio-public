#!/bin/sh
# Copies the universal decoration engine (decor/) into the phone project, so
# both Quickshell processes draw the same motifs from the same document.
# Only files inside decor/ are replaced; nothing else in the phone changes.
set -eu
project=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)
phone_dir=${CRIMSON_NOIR_DIR:-"$HOME/crimson-noir"}
[ -f "$phone_dir/shell.qml" ] || { echo "No se encontró el teléfono en $phone_dir" >&2; exit 1; }
mkdir -p "$phone_dir/decor"
for f in "$project"/decor/*; do
    name=$(basename "$f")
    if ! cmp -s "$f" "$phone_dir/decor/$name"; then
        cp "$f" "$phone_dir/decor/$name.tmp" && mv "$phone_dir/decor/$name.tmp" "$phone_dir/decor/$name"
        echo "actualizado decor/$name"
    fi
done
