#!/bin/bash
set -euo pipefail
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

if ! command -v brew >/dev/null || ! /usr/bin/xcode-select -p >/dev/null 2>&1; then
    echo "Install Homebrew and Xcode Command Line Tools before running this installer." >&2
    exit 1
fi
prefix="$(brew --prefix)"
case "$prefix" in
    /opt/homebrew|/usr/local) ;;
    *) echo "Use the standard Homebrew prefix for your Mac." >&2; exit 1 ;;
esac
brew_dir="$prefix/libexec/company-vpn-local"
command_path="$prefix/bin/company-vpn"
app="/Applications/Cisco Hero Client.app"
legacy="/Applications/Company VPN.app"

if [[ -e "$command_path" || -L "$command_path" ]]; then
    if [[ ! -L "$command_path" || "$(/usr/bin/readlink "$command_path")" != "$brew_dir/company-vpn" ]]; then
        echo "The company-vpn command is already owned by another installation." >&2
        exit 1
    fi
    if [[ "$("$command_path" status)" != "Company VPN is off." ]]; then
        echo "Disconnect company-vpn before updating it." >&2
        exit 1
    fi
fi
if [[ -e "$app" && "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$app/Contents/Info.plist" 2>/dev/null || true)" != local.company-vpn.dashboard ]]; then
    echo "An unrelated application already uses the name Cisco Hero Client." >&2
    exit 1
fi

if [[ ! -x "$prefix/bin/openconnect" ]]; then brew install openconnect; fi
"$root/script/build_and_run.sh" --build

stage="$(/usr/bin/mktemp -d "${TMPDIR:-/tmp}/cisco-hero-install.XXXXXXXX")"
trap '/bin/rm -rf "$stage"' EXIT
bundle="$stage/Cisco Hero Client.app"
dist="$root/dist"
mkdir -p "$bundle/Contents/MacOS" "$bundle/Contents/Resources" "$brew_dir"
/usr/bin/install -m 755 "$dist/Cisco Hero Client.app/Contents/MacOS/CiscoHeroClient" "$bundle/Contents/MacOS/CiscoHeroClient"
/usr/bin/install -m 644 "$dist/Cisco Hero Client.app/Contents/Info.plist" "$bundle/Contents/Info.plist"
/usr/bin/install -m 644 "$dist/Cisco Hero Client.app/Contents/Resources/AppIcon.icns" "$bundle/Contents/Resources/AppIcon.icns"
/usr/bin/xattr -rd com.apple.FinderInfo "$bundle" 2>/dev/null || true
/usr/bin/codesign --force --sign - "$bundle"
/usr/bin/xattr -rd com.apple.FinderInfo "$bundle" 2>/dev/null || true
/usr/bin/codesign --verify --strict "$bundle"

app_files() {
    if [[ -w /Applications ]]; then "$@"; else /usr/bin/sudo "$@"; fi
}

/usr/bin/pkill -x -u "$(/usr/bin/id -u)" CiscoHeroClient 2>/dev/null || true
/usr/bin/pkill -x -u "$(/usr/bin/id -u)" CompanyVPN 2>/dev/null || true
if [[ -e "$app" ]]; then app_files /bin/mv "$app" "$stage/Previous.app"; fi
if ! app_files /bin/mv "$bundle" "$app" || ! /usr/bin/codesign --verify --strict "$app"; then
    if [[ -e "$app" ]]; then app_files /bin/mv "$app" "$stage/Failed.app"; fi
    if [[ -e "$stage/Previous.app" ]]; then app_files /bin/mv "$stage/Previous.app" "$app"; fi
    exit 1
fi

/usr/bin/install -m 755 "$root/script/company-vpn" "$brew_dir/company-vpn"
/usr/bin/install -m 755 "$dist/company-vpn-keychain" "$brew_dir/company-vpn-keychain"
/usr/bin/install -m 644 "$dist/authorize.scpt" "$brew_dir/authorize.scpt"
if [[ ! -L "$command_path" ]]; then /bin/ln -s "$brew_dir/company-vpn" "$command_path"; fi

if [[ -e "$legacy" && "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$legacy/Contents/Info.plist" 2>/dev/null || true)" == local.company-vpn.dashboard ]]; then
    app_files /bin/mv "$legacy" "$stage/Legacy.app"
fi

printf 'Installed %s and %s.\n' "$app" "$command_path"
