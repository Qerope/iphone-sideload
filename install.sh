#!/usr/bin/env bash
# Installs iphone-sideload for the current user:
#   ~/.local/bin/sideload-watch.sh          the watcher
#   ~/.local/bin/pyd-pairing.py             reads the iPhone's pairing file from usbmuxd (for Pyd)
#   ~/.local/bin/isideload-install          isideload's installer, built from upstream + patches/
#   ~/Applications/Sideload Menu.app        the menu bar app
#   ~/Library/LaunchAgents/com.iphone-sideload.*.plist   watcher (every minute) and menu (at login)
#   ~/.config/iphone-sideload/config.sh     your settings (created once, never overwritten)
# It never asks for or stores your Apple ID password; see the printed steps at the end.
set -euo pipefail

HERE=$(cd "$(dirname "$0")" && pwd)
BIN="$HOME/.local/bin"
SHARE="$HOME/.local/share/iphone-sideload"
CONF="$HOME/.config/iphone-sideload"
APPS="$HOME/Applications"
AGENTS="$HOME/Library/LaunchAgents"
ISIDELOAD_REPO="https://github.com/nab138/isideload.git"
ISIDELOAD_REV="326e56229d0727cb6e7b34c8cf03e37e2cd3e17d"   # tested; the patch is written against it

step() { printf '\n\033[1m==> %s\033[0m\n' "$1"; }
fail() { printf '\033[31mError: %s\033[0m\n' "$1" >&2; exit 1; }

command -v git >/dev/null || fail "git is required (xcode-select --install)"
command -v swiftc >/dev/null || fail "swiftc is required (xcode-select --install)"
command -v cargo >/dev/null || fail "cargo is required (brew install rust)"
mkdir -p "$BIN" "$SHARE" "$CONF" "$APPS" "$AGENTS" "$HOME/.local/state/iphone-sideload"

step "Watcher"
install -m 755 "$HERE/scripts/sideload-watch.sh" "$BIN/sideload-watch.sh"
install -m 755 "$HERE/scripts/pyd-pairing.py" "$BIN/pyd-pairing.py"
if [[ -f "$CONF/config.sh" ]]; then
  echo "Keeping existing $CONF/config.sh"
else
  install -m 644 "$HERE/config.example.sh" "$CONF/config.sh"
  echo "Created $CONF/config.sh. Edit it to list your apps."
fi

step "isideload installer (upstream at $ISIDELOAD_REV + patches/isideload.patch)"
SRC="$SHARE/isideload-src"
[[ -d "$SRC/.git" ]] || git clone --quiet "$ISIDELOAD_REPO" "$SRC"
git -C "$SRC" fetch --quiet origin
git -C "$SRC" checkout --quiet -f "$ISIDELOAD_REV"
git -C "$SRC" apply "$HERE/patches/isideload.patch"
(cd "$SRC/examples/minimal" && cargo build --release --quiet)
install -m 755 "$SRC/target/release/minimal" "$BIN/isideload-install"

step "Menu bar app"
APP="$APPS/Sideload Menu.app"
mkdir -p "$APP/Contents/MacOS"
install -m 644 "$HERE/menu/Info.plist" "$APP/Contents/Info.plist"
swiftc -O "$HERE/menu/main.swift" -o "$APP/Contents/MacOS/SideloadMenu"

step "Start at login and every minute"
render() { sed "s#__HOME__#$HOME#g" "$1" > "$2"; }
for name in watch menu; do
  label="com.iphone-sideload.$name"
  render "$HERE/launchd/$label.plist" "$AGENTS/$label.plist"
  launchctl bootout "gui/$(id -u)/$label" 2>/dev/null || true
  launchctl bootstrap "gui/$(id -u)" "$AGENTS/$label.plist"
done

step "Done"
cat <<EOF
Next:
  1. Edit $CONF/config.sh and list your apps (APP_REPOS and LOCAL_IPAS).
  2. Store your Apple ID password in the Keychain (Terminal will prompt for it):
       security add-generic-password -s sideload-apple -a "<your-apple-id>" -w
  3. Plug in the iPhone once, trust the Mac, and run this once in Terminal (it reads the
     password from the Keychain and asks for the 2FA code):
       ISIDELOAD_PASSWORD="\$(security find-generic-password -s sideload-apple -w)" $BIN/isideload-install "<your-apple-id>" - "<app>.ipa"
     Later runs do not ask for the 2FA code.
  4. Open the menu bar icon and choose an install.
Log: $HOME/.local/state/iphone-sideload/watch.log
EOF
