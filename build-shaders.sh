#!/bin/sh
set -eu
cd "$(dirname "$0")"
for file in Hover.frag Pointer.frag Prism.frag; do
  "${QSB:-/usr/lib/qt6/bin/qsb}" --glsl "100 es,120,150" -o "$file.qsb" "$file"
done
