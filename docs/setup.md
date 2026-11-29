# Setup

This walks through a fresh install. It assumes the Mac has none of the tools yet.

## 1. Prerequisites

```sh
xcode-select --install          # git and swiftc
brew install rust               # cargo, to build isideload
brew install gh                 # only if your apps come from GitHub releases
gh auth login                   # same: needed by install-latest.sh
```

## 2. Install

```sh
git clone https://github.com/Qerope/iphone-sideload.git
cd iphone-sideload
./install.sh
```

`install.sh` does these things, and it can be re-run safely:

- copies the watcher to `~/.local/bin/sideload-watch.sh`
- clones isideload into `~/.local/share/iphone-sideload/isideload-src`, checks out the pinned commit, applies `patches/isideload.patch`, and builds it to `~/.local/bin/isideload-install`
- builds the menu bar app to `~/Applications/Sideload Menu.app`
- writes two LaunchAgents to `~/Library/LaunchAgents` and loads them (the watcher every 60 seconds, the menu at login)
- creates `~/.config/iphone-sideload/config.sh` if it doesn't exist. An existing file is never overwritten.

It never asks for your Apple ID password.

## 3. Configure your apps

Edit `~/.config/iphone-sideload/config.sh`:

```sh
# Folders with an install-latest.sh that downloads the newest release .ipa.
APP_REPOS=(
  "$HOME/Git/my-app"
)

# Local .ipa files, as "Name=/path/to/file.ipa".
LOCAL_IPAS=(
  "Example=$HOME/Downloads/example.ipa"
)
```

The app name is the folder name for `APP_REPOS`, and the text before `=` for `LOCAL_IPAS`. The menu uses these names.

An `install-latest.sh` must print a line `iOS app: <path-to-ipa> (sideload ...)` when it finishes. The watcher reads that path. Any script that downloads the newest `.ipa` and prints that line works.

## 4. Store your Apple ID password

```sh
security add-generic-password -s sideload-apple -a "<your-apple-id>" -w
```

Terminal prompts for the password. The account name (`-a`) must be the Apple ID. The service name (`-s`) must match `KEYCHAIN_SERVICE` in `config.sh`, which defaults to `sideload-apple`.

To change the password later:

```sh
security add-generic-password -U -s sideload-apple -a "<your-apple-id>" -w
```

## 5. First login (2FA, once)

Plug the iPhone in, unlock it, and tap **Trust** if asked. Then, in Terminal:

```sh
ISIDELOAD_PASSWORD="$(security find-generic-password -s sideload-apple -w)" ~/.local/bin/isideload-install "<your-apple-id>" - "/path/to/app.ipa"
```

isideload asks for a 2FA code and a team selection. Answer them. After that, later runs don't ask for the 2FA code.

## 6. Check it works

- Menu bar: choose **Install <app>**.
- Or from Terminal:
  ```sh
  SIDELOAD_FORCE=1 SIDELOAD_ONLY=<app> bash ~/.local/bin/sideload-watch.sh
  ```
- Then read `~/.local/state/iphone-sideload/watch.log`.

## Updating

```sh
cd iphone-sideload && git pull && ./install.sh
```

Your `config.sh` is kept.

## Uninstalling

```sh
launchctl bootout gui/$(id -u)/com.iphone-sideload.watch
launchctl bootout gui/$(id -u)/com.iphone-sideload.menu
rm ~/Library/LaunchAgents/com.iphone-sideload.*.plist
rm -rf ~/Applications/"Sideload Menu.app" ~/.local/bin/sideload-watch.sh ~/.local/bin/isideload-install
rm -rf ~/.local/share/iphone-sideload ~/.config/iphone-sideload ~/.local/state/iphone-sideload
security delete-generic-password -s sideload-apple
```
