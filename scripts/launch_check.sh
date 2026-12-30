#!/bin/zsh
# Opens the built app with a folder of its own and no HubMachine address, looks for its window, and quits it. Nothing is installed.
set -euo pipefail
cd "$(dirname "$0")/.."
app="$PWD/dist/Hubvessa.app"; app="$(cd "$(dirname "$app")" && pwd -P)/$(basename "$app")"; home="$(mktemp -d)"
trap 'rm -rf "$home"' EXIT
open -n -g --env HUBVESSA_HOME="$home" "$app"; sleep 5
pid=""
for cand in $(pgrep -x Hubvessa || true); do
  cmd="$(ps -p "$cand" -o command= || true)"
  if [[ "$cmd" == "$app/Contents/MacOS/Hubvessa" || "$cmd" == "$app/Contents/MacOS/Hubvessa "* ]]; then pid="$cand"; break; fi
done
[[ -n "$pid" ]] || { echo "FAIL  the app did not stay open"; exit 1; }
cat > "$home/look.swift" <<'END'
import CoreGraphics
let me = Int(CommandLine.arguments[1])!
let w = (CGWindowListCopyWindowInfo([.optionAll], kCGNullWindowID) as? [[String: Any]] ?? []).filter { $0[kCGWindowOwnerPID as String] as? Int == me && $0[kCGWindowLayer as String] as? Int == 0 }
for x in w { let b = x[kCGWindowBounds as String] as! [String: Double]; if b["Width"]! >= 1200 { print("window \(Int(b["Width"]!)) x \(Int(b["Height"]!))") } }
END
seen="$(swift "$home/look.swift" "$pid")"; echo "$seen"
echo "network connections: $(lsof -nP -a -i -p "$pid" 2>/dev/null | tail -n +2 | wc -l | tr -d ' ')"
kill -TERM "$pid"; sleep 1
if [[ -n "$seen" ]]; then echo "PASS  launch check"; else echo "FAIL  no window"; exit 1; fi
