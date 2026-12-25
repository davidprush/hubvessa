#!/bin/zsh
# Packages Resources/AppIcon.icns from the 1024-pixel master picture. Usage: scripts/make_icon.sh [master.png]
set -euo pipefail
cd "$(dirname "$0")/.."
master="$PWD/Resources/AppIcon-1024.png"; [[ $# -gt 0 ]] && master="$1"
work="$(mktemp -d)"; trap 'rm -rf "$work"' EXIT; mkdir "$work/AppIcon.iconset"
for n in 16 32 128 256 512; do
  sips -z $n $n "$master" --out "$work/AppIcon.iconset/icon_$n"x"$n.png" >/dev/null
  sips -z $((n * 2)) $((n * 2)) "$master" --out "$work/AppIcon.iconset/icon_$n"x"$n@2x.png" >/dev/null
done
iconutil -c icns "$work/AppIcon.iconset" -o Resources/AppIcon.icns
