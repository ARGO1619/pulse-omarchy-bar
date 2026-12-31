#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
command -v patch >/dev/null
folder="$HOME/.config/omarchy/plugins/$(id -un).notifications"
source=/usr/share/omarchy/shell/plugins/notifications/Service.qml
if [[ -e "$folder" || "$(sha256sum "$source"|cut -d' ' -f1)" != "$(cat notifications.sha256)" ]];then
 echo "Версия уведомлений отличается или копия уже существует. Ничего не изменено."
 exit 1
fi
stage=$(mktemp -d)
trap 'rm -f "$stage/Service.qml"; rmdir "$stage"' EXIT
patch --quiet -o "$stage/Service.qml" "$source" <notifications.patch
omarchy plugin clone omarchy.notifications
cmp "$source" "$folder/Service.qml"
install -m644 "$stage/Service.qml" "$folder/Service.qml"
omarchy-restart-shell
