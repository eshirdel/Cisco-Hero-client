#!/bin/bash
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
if [[ "${1:-}" != --from-build ]]; then "$root/script/build_and_run.sh" --build; fi

dist="$root/dist"
app="$dist/Cisco Hero Client.app"
version="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$app/Contents/Info.plist")"
name="Cisco-Hero-Client-${version}-macOS-universal.dmg"
stage="$(/usr/bin/mktemp -d "${TMPDIR:-/tmp}/cisco-hero-dmg.XXXXXXXX")"
trap '/bin/rm -rf "$stage"' EXIT
layout="$stage/layout"
mkdir "$layout"

/usr/bin/ditto --noextattr "$app" "$layout/Cisco Hero Client.app"
/usr/bin/xattr -rd com.apple.FinderInfo "$layout/Cisco Hero Client.app" 2>/dev/null || true
/usr/bin/codesign --verify --deep --strict "$layout/Cisco Hero Client.app"
/bin/ln -s /Applications "$layout/Applications"
cat > "$layout/Read Me.txt" <<'TEXT'
Cisco Hero Client

Drag Cisco Hero Client to Applications, eject this disk image, then open the installed app.

Requires macOS 14 or later and OpenConnect from Homebrew. If Homebrew is already installed, the app can install OpenConnect for you. The DMG includes the dashboard and its helpers. To install the optional company-vpn Terminal command, use script/install.sh from the repository.

Guide: https://github.com/eshirdel/Cisco-Hero-client
TEXT
/usr/bin/hdiutil create -volname "Cisco Hero Client" -srcfolder "$layout" -fs HFS+ \
    -format UDZO "$stage/$name" >/dev/null
/usr/bin/hdiutil verify "$stage/$name" >/dev/null
/bin/mv -f "$stage/$name" "$dist/$name"
(cd "$dist" && /usr/bin/shasum -a 256 "$name" > "$name.sha256")
printf '%s\n' "$dist/$name"
