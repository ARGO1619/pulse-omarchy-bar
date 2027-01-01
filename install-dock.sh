#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
source=/usr/share/omarchy/shell/plugins/dock/DockWindow.qml
folder="$HOME/.config/omarchy/plugins/${USER:-$(id -un)}.dock"
if [[ -e "$folder" || -L "$folder" ]]; then
  echo "Existing dock clone at $folder. No changes made." >&2
  exit 1
fi
if [[ ! -f "$source" || "$(sha256sum "$source" | cut -d' ' -f1)" != "$(cat dock/DockWindow.sha256)" ]]; then
  echo "Unsupported Omarchy dock version. No changes made." >&2
  exit 1
fi
stage=$(mktemp -d)
trap 'rm -f "$stage/DockWindow.qml"; rmdir "$stage"' EXIT
patch --batch --fuzz=0 -o "$stage/DockWindow.qml" "$source" < dock/DockWindow.patch
omarchy plugin clone omarchy.dock
cmp "$source" "$folder/DockWindow.qml"
install -m644 dock/{PulsePrefs,PulsePeek,PulseTile}.qml "$folder/"
install -m644 "$stage/DockWindow.qml" "$folder/"
omarchy-restart-shell
