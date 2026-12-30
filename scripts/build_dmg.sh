#!/bin/zsh
# Builds dist/Hubvessa.dmg and its SHA-256, or in the folder named by HUBVESSA_DIST. Needs Xcode's Swift 6.2 or later. No administrator rights are used.
set -euo pipefail
cd "$(dirname "$0")/.."
root="$PWD"
[[ "$(uname -m)" == arm64 ]] || { echo "Build this on an Apple Silicon Mac." >&2; exit 1; }

# Source paths are replaced so nothing about the building Mac ends up in the app. Two jobs keep memory use low and stay under the 2 GB swap cap.
flags=(-c release --arch arm64 -j 2 -Xswiftc -file-prefix-map -Xswiftc "$root=/hubvessa" -Xswiftc -gnone)
swift build "${flags[@]}" --product Hubvessa
swift build "${flags[@]}" --product hubvessactl
bin="$(swift build "${flags[@]}" --show-bin-path)"

dist="${HUBVESSA_DIST:-dist}"
app="$dist/Hubvessa.app"
rm -rf "$app" "$dist/Hubvessa.dmg" "$dist/Hubvessa.dmg.sha256"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Helpers" "$app/Contents/Resources"
cp "$bin/Hubvessa" "$app/Contents/MacOS/Hubvessa"
cp "$bin/hubvessactl" "$app/Contents/Helpers/hubvessactl"
cp Resources/Info.plist "$app/Contents/Info.plist"
printf 'APPL????' > "$app/Contents/PkgInfo"
cp Resources/AppIcon.icns "$app/Contents/Resources/AppIcon.icns"
cp LICENSE NOTICE "$app/Contents/Resources/"
cp -R LICENSES "$app/Contents/Resources/LICENSES"
cp README.md OPEN-ANYWAY.md "$app/Contents/Resources/"
# An edition with other names carries them here; without a file it is HubMachine and Strategist until a hub says otherwise.
if [[ -n "${HUBVESSA_PROFILE:-}" ]]; then cp "$HUBVESSA_PROFILE" "$app/Contents/Resources/profile.json"; chmod 644 "$app/Contents/Resources/profile.json"; fi
span="libswiftCompatibilitySpan.dylib"
for exe in "$app/Contents/MacOS/Hubvessa" "$app/Contents/Helpers/hubvessactl"; do
  strip -S -x "$exe"
  # Only the system's own library folders are searched at run time.
  while IFS= read -r p; do
    [[ -n "$p" ]] || continue
    [[ "$p" == /usr/lib/swift ]] || install_name_tool -delete_rpath "$p" "$exe" 2>/dev/null
  done < <(otool -l "$exe" | awk '/LC_RPATH/{f=1} f&&/ path /{print $2; f=0}')
  # A part of Swift that macOS 15 does not have is carried along when it is needed.
  if otool -L "$exe" | grep -q "$span"; then
    mkdir -p "$app/Contents/Frameworks"
    cp "$(dirname "$(dirname "$(xcrun -f swiftc)")")/lib/swift-6.2/macosx/$span" "$app/Contents/Frameworks/"
    install_name_tool -add_rpath @executable_path/../Frameworks "$exe" 2>/dev/null
  fi
  if otool -L "$exe" | tail -n +2 | awk '{print $1}' | grep -v "@rpath/$span" | grep -vE '^(/usr/lib/|/System/Library/)'; then echo "A library outside macOS is needed." >&2; exit 1; fi
  if strings -a "$exe" | grep -F "$HOME"; then echo "The app holds a path from this Mac." >&2; exit 1; fi
done
xattr -cr "$app"
plutil -lint "$app/Contents/Info.plist"
[[ -d "$app/Contents/Frameworks" ]] && codesign --force --sign - "$app/Contents/Frameworks/$span"
codesign --force --sign - "$app/Contents/Helpers/hubvessactl"
codesign --force --sign - "$app"
codesign --verify --deep --strict --verbose=2 "$app"

stage="$(mktemp -d)"
trap 'rm -rf "$stage"' EXIT
cp -R "$app" "$stage/"
cp README.md OPEN-ANYWAY.md LICENSE NOTICE "$stage/"
cp -R LICENSES "$stage/LICENSES"
ln -s /Applications "$stage/Applications"
hdiutil create -volname Hubvessa -srcfolder "$stage" -fs HFS+ -format UDZO -ov "$dist/Hubvessa.dmg"
hdiutil verify "$dist/Hubvessa.dmg"
(cd "$dist" && shasum -a 256 Hubvessa.dmg | tee Hubvessa.dmg.sha256)
