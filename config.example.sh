# iphone-sideload config. install.sh copies this to ~/.config/iphone-sideload/config.sh.
# It is a shell file that the watcher sources, so keep it to plain assignments.

# App folders. Each must contain install-latest.sh, which downloads the newest release .ipa
# and prints a line "iOS app: <path> (sideload ...)". The app name is the folder name.
APP_REPOS=(
  "$HOME/Git/my-app"
)

# Local .ipa files, as "Name=/path/to/file.ipa". Used as-is (no download).
LOCAL_IPAS=(
  # "Example=$HOME/Downloads/example.ipa"
)

# Anisette servers used for Apple login, tried in order. Public third-party servers come and go;
# keep a few. See docs/troubleshooting.md if all of them are down.
ANISETTE_URLS=(
  https://ani.stikstore.app
  https://ani.sidestore.io
  https://ani.iloader.app
)

# Pyd (optional): your Pyd server's SSH login, e.g. "ubuntu@204.216.106.35". When set, every .ipa the watcher
# fetches is also added to the iPhone's Pyd › Devices › Apps list, and the iPhone's pairing file is uploaded
# while it's plugged in. Then the iPhone re-signs those apps on its own (through LocalDevVPN) when it's away
# from this Mac. Pyd uses the same anisette servers as ANISETTE_URLS above.
PYD_SSH=""

# Keychain item that holds your Apple ID (as its account) and password. Create it with:
#   security add-generic-password -s sideload-apple -a "<your-apple-id>" -w
KEYCHAIN_SERVICE=sideload-apple

# The isideload installer that install.sh builds.
ISIDELOAD_BIN="$HOME/.local/bin/isideload-install"
