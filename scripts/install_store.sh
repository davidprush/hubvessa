#!/bin/zsh
# Sets up the message store in this account. Run it on the Mac that keeps the messages. No administrator rights, no background service.
# Usage: scripts/install_store.sh [path to hubvessactl]
set -euo pipefail
cd "$(dirname "$0")/.."
from="dist/Hubvessa.app/Contents/Helpers/hubvessactl"; [[ $# -gt 0 ]] && from="$1"
[[ -x "$from" ]] || { echo "Build the app first, or give the path to hubvessactl." >&2; exit 1; }
mkdir -p "$HOME/Hubvessa/bin"
# A new file is moved into place, so an app that is connected keeps the copy it started.
cp "$from" "$HOME/Hubvessa/bin/hubvessactl.new"
mv -f "$HOME/Hubvessa/bin/hubvessactl.new" "$HOME/Hubvessa/bin/hubvessactl"
"$HOME/Hubvessa/bin/hubvessactl" init
