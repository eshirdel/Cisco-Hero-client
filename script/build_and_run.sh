#!/bin/bash
set -euo pipefail
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
mode="${1:-run}"
case "$mode" in run|--build|--verify) ;; *) echo "Usage: $0 [--build|--verify]" >&2; exit 2;; esac

build="$root/.build"
dist="$root/dist"
stage="$(/usr/bin/mktemp -d "${TMPDIR:-/tmp}/cisco-hero-build.XXXXXXXX")"
trap '/bin/rm -rf "$stage"' EXIT
bundle="$stage/Cisco Hero Client.app"
runtime="$bundle/Contents/Resources/runtime"
helpers="$bundle/Contents/Helpers"
mkdir -p "$bundle/Contents/MacOS" "$runtime" "$helpers" "$build/module-cache" "$dist"

for arch in arm64 x86_64; do
    flags=(-parse-as-library -O -target "$arch-apple-macos14.0" -module-cache-path "$build/module-cache")
    /usr/bin/swiftc "${flags[@]}" "$root/Sources/Shared/Credentials.swift" "$root"/Sources/App/*.swift \
        -o "$stage/CiscoHeroClient-$arch"
    /usr/bin/swiftc "${flags[@]}" "$root/Sources/Shared/Credentials.swift" "$root/Sources/Keychain/Keychain.swift" \
        -o "$stage/company-vpn-keychain-$arch"
done
/usr/bin/lipo -create "$stage/CiscoHeroClient-arm64" "$stage/CiscoHeroClient-x86_64" -output "$bundle/Contents/MacOS/CiscoHeroClient"
/usr/bin/lipo -create "$stage/company-vpn-keychain-arm64" "$stage/company-vpn-keychain-x86_64" -output "$helpers/company-vpn-keychain"
/usr/bin/install -m 755 "$root/script/company-vpn" "$runtime/company-vpn"
/usr/bin/osacompile -o "$runtime/authorize.scpt" "$root/script/authorize.applescript"

iconset="$stage/AppIcon.iconset"
mkdir "$iconset"
for size in 16 32 128 256 512; do
    /usr/bin/sips -z "$size" "$size" "$root/assets/AppIcon.png" --out "$iconset/icon_${size}x${size}.png" >/dev/null
    doubled=$((size * 2))
    /usr/bin/sips -z "$doubled" "$doubled" "$root/assets/AppIcon.png" --out "$iconset/icon_${size}x${size}@2x.png" >/dev/null
done
/usr/bin/iconutil --convert icns --output "$bundle/Contents/Resources/AppIcon.icns" "$iconset"

cat > "$bundle/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "https://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>CiscoHeroClient</string>
<key>CFBundleIdentifier</key><string>local.company-vpn.dashboard</string>
<key>CFBundleName</key><string>Cisco Hero Client</string>
<key>CFBundleDisplayName</key><string>Cisco Hero Client</string>
<key>CFBundleIconFile</key><string>AppIcon</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleVersion</key><string>4</string>
<key>CFBundleShortVersionString</key><string>1.3.0</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>NSPrincipalClass</key><string>NSApplication</string>
</dict></plist>
PLIST

/usr/bin/xattr -rd com.apple.FinderInfo "$bundle" 2>/dev/null || true
/usr/bin/xattr -rd com.apple.ResourceFork "$bundle" 2>/dev/null || true
identity="${CISCO_HERO_SIGNING_IDENTITY:--}"
sign_flags=(--force --sign "$identity")
if [[ "$identity" != - ]]; then sign_flags+=(--options runtime --timestamp); fi
/usr/bin/codesign "${sign_flags[@]}" "$helpers/company-vpn-keychain"
/usr/bin/codesign "${sign_flags[@]}" "$bundle"
/usr/bin/xattr -rd com.apple.FinderInfo "$bundle" 2>/dev/null || true
/usr/bin/codesign --verify --deep --strict "$bundle"

/bin/rm -rf "$dist/Cisco Hero Client.app"
/usr/bin/ditto --noextattr "$bundle" "$dist/Cisco Hero Client.app"
/usr/bin/install -m 755 "$helpers/company-vpn-keychain" "$dist/company-vpn-keychain"
/usr/bin/install -m 644 "$runtime/authorize.scpt" "$dist/authorize.scpt"

if [[ "$mode" != --build ]]; then
    /usr/bin/pkill -x -u "$(/usr/bin/id -u)" CiscoHeroClient 2>/dev/null || true
    /usr/bin/open -n "$dist/Cisco Hero Client.app"
    if [[ "$mode" == --verify ]]; then
        for ((attempt=0; attempt<15; attempt++)); do
            if /usr/bin/pgrep -x CiscoHeroClient; then exit 0; fi
            sleep 1
        done
        exit 1
    fi
fi
