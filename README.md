# Cisco Hero Client

[فارسی](README.fa.md)

<img src="assets/AppIcon.png" width="120" alt="Cisco Hero Client icon">

An independent macOS app and CLI for Cisco AnyConnect-compatible VPNs, powered by OpenConnect.

## Install from DMG

1. Download the macOS DMG from [Releases](https://github.com/eshirdel/Cisco-Hero-client/releases/latest).
2. Open it, drag **Cisco Hero Client** to **Applications**, then open the installed copy.
3. The app needs OpenConnect from [Homebrew](https://brew.sh/). If Homebrew is already installed, click **Install OpenConnect** in the app or run `brew install openconnect`.

Requires macOS 14 or later. The DMG supports Apple silicon and Intel and includes the app's helpers. The published build is ad-hoc signed and is not Apple-notarized.

### Install from source or add the Terminal command

Install Homebrew and Xcode Command Line Tools (`xcode-select --install`), then run:

```sh
git clone https://github.com/eshirdel/Cisco-Hero-client.git
cd Cisco-Hero-client
./script/install.sh
```

The installer adds OpenConnect if needed and puts **Cisco Hero Client** in Applications.

## Set up and connect

1. Open **Cisco Hero Client**, choose setup, and enter the server hostname or HTTPS URL, username, and password. Leave the IP override blank unless you need a fixed address for that hostname.
2. If your gateway uses TOTP, enter the Base32 secret or an `otpauth://totp` link. Leave it blank for password-only login. The dashboard will show **OTP not set**. With a key, it shows only the first three digits of the current code.
3. Click **Connect** or **Disconnect**. You can edit the server, username, password, or OTP secret later. Settings are stored in your local macOS Keychain.

```sh
company-vpn on
company-vpn off
company-vpn status
```

macOS may ask for administrator approval to change routes. The client checks that internet traffic uses the tunnel and disconnects if that check fails. The gateway must support non-browser authentication.
