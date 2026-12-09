# iphone-sideload

> **Archived.** The watcher now lives in [Pyd](https://github.com/Qerope/Pyd) (`Pyd/Sideload/`), which runs it from its Mac app and talks to the Pyd server through its own API. The standalone version is kept as it was in [`archive/`](archive/); paths below are relative to that folder.

Install your own iOS apps on your iPhone from a Mac with a free Apple ID. No paid developer account and no Xcode project needed. A watcher re-signs the apps before the 7-day signature expires, and a menu bar app installs any of them on demand.

## What it does

- **Watches for the iPhone** over USB or Wi-Fi sync. When an app's signature is close to expiring (less than 2 days left), it re-signs and installs the latest build. When one of your repos publishes a new release, it installs that within about 10 minutes of the iPhone being reachable, so updates arrive on their own.
- **Gets the latest build** from apps you build yourself: any folder with an `install-latest.sh` that downloads the newest release `.ipa`. Or it uses a local `.ipa` file.
- **Signs and installs headless** with [isideload](https://github.com/nab138/isideload) (MIT). Your Apple ID password comes from the macOS Keychain. After the first 2FA prompt, later runs don't ask again.
- **Survives a down Apple login server.** It tries a list of anisette servers in turn.
- **Menu bar app** with one item per app and an **Install All** item.
- **Works with [Pyd](https://github.com/Qerope/Pyd)'s Apps tab (optional).** Set `PYD_SSH`, and every build the watcher fetches is also added to Pyd, along with the iPhone's pairing file. Away from the Mac, the iPhone then re-signs and installs those apps on itself through LocalDevVPN, like SideStore. See [How it works](docs/how-it-works.md#pyd-the-iphone-refreshes-itself).

## Inside Pyd

The [Pyd](https://github.com/Qerope/Pyd) Mac app bundles this watcher and isideload (`Pyd/Sideload/`) and runs them itself every minute, with an **Install on iPhone** menu in its menu bar item. It uses the same config, Keychain item and state folder. Pyd's copy stays off while this repo's LaunchAgent is installed, so remove that (`launchctl bootout gui/$(id -u)/com.iphone-sideload.watch` and delete its plist) when you switch.

## Requirements

- A Mac on macOS 13 or later, with Xcode Command Line Tools (`xcode-select --install`)
- [Homebrew](https://brew.sh), then `brew install rust` (the installer builds isideload)
- A free Apple ID, and an iPhone that trusts this Mac
- For apps fetched from GitHub: [`gh`](https://cli.github.com), logged in

## Quick start

```sh
git clone https://github.com/Qerope/iphone-sideload.git
cd iphone-sideload
./install.sh
```

Then:

1. Edit `~/.config/iphone-sideload/config.sh` and list your apps.
2. Store your Apple ID password in the Keychain. Terminal prompts for it, so it stays out of your shell history:
   ```sh
   security add-generic-password -s sideload-apple -a "<your-apple-id>" -w
   ```
3. Plug the iPhone in once and run the first login in Terminal. This is the only step that asks for a 2FA code:
   ```sh
   ISIDELOAD_PASSWORD="$(security find-generic-password -s sideload-apple -w)" ~/.local/bin/isideload-install "<your-apple-id>" - "<app>.ipa"
   ```
4. Use the menu bar icon, or wait. The watcher runs every minute and acts when the iPhone is reachable.

Full steps are in [docs/setup.md](docs/setup.md).

## How it's laid out

| Path | What |
| --- | --- |
| `install.sh` | Installs everything below for the current user |
| `scripts/sideload-watch.sh` | The watcher (runs every minute, and on demand from the menu) |
| `config.example.sh` | Settings template, copied to `~/.config/iphone-sideload/config.sh` |
| `menu/` | Menu bar app source (Swift, built with `swiftc`) |
| `launchd/` | LaunchAgent templates for the watcher and the menu |
| `scripts/pyd-pairing.py` | Reads the iPhone's pairing file from usbmuxd, for Pyd |
| `patches/isideload.patch` | Makes isideload's anisette server configurable, and shares its signing key and certificate with Pyd |

## Docs

- [Setup](docs/setup.md): prerequisites, configuration, first login
- [How it works](docs/how-it-works.md): detection, signature timers, server rotation, logs
- [Troubleshooting](docs/troubleshooting.md): the errors you're likely to see
- [Security and limits](docs/security.md): where your password lives, third-party servers, Apple's free-account limits

## Limits

- Free Apple IDs sign an app for **7 days**. The watcher renews it before that.
- Apple caps how many app IDs a free account can register per week. Each app with extensions uses several. Installs fail when the cap is reached.
- The anisette servers are third-party public services, and they come and go. Keep a few in `ANISETTE_URLS`.
- isideload is a library that is still being rewritten upstream. This repo pins a commit and applies one patch.

## Credits

- [isideload](https://github.com/nab138/isideload) by nab138 (MIT). The patch in this repo modifies its `examples/minimal`.
- Sideloadly is used as an optional fallback when isideload fails.

## License

No license yet. All rights reserved until one is added.
