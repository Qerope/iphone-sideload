# Security and limits

## Your Apple ID password

- The password is stored in the macOS Keychain, in the item named by `KEYCHAIN_SERVICE`. It's never written to a file in this repo or in your config.
- **isideload's installer takes the password as a command-line argument.** For the length of each run, other users on the same Mac can see it in `ps`. On a Mac you share with others, don't use this setup. On your own Mac, the risk is small, but it's real.
- The watcher reads the password with `security find-generic-password -w`. The Keychain may ask the first time a new program reads it. Choose "Always Allow" only for programs you trust.
- Use an Apple ID set up for this, if you'd rather not use your main one. The 2FA prompt still applies.

## Anisette servers

Each login sends device-identifying data to an anisette server. The servers in the default config are public, third-party services, not Apple's. Only use servers you're willing to trust with that data. Put them in `ANISETTE_URLS`, and remove any you don't trust.

## What this repo does and doesn't contain

- No Apple ID, password, token, or `.ipa` file. `.gitignore` excludes `*.ipa`, `*.mobileprovision`, and `config.sh` from this repo.
- The isideload source isn't vendored. `install.sh` clones it from upstream at a pinned commit and applies `patches/isideload.patch` (configurable anisette server; key sharing with Pyd).
- Your personal config lives in `~/.config/iphone-sideload/`, outside the repo.

## Apple's limits

- Free Apple IDs sign each app for 7 days. This setup only renews apps you own or have the right to install.
- Free accounts have a weekly cap on app IDs. Exceeding it blocks installs until the window resets.
- Apple can change its login or signing endpoints at any time. When that happens, isideload and anything built on it may stop working until upstream fixes it.

## Scope

Use this to install builds of apps you develop, or apps you already have a licence to run, on devices you own. Don't use it to distribute apps to other people, or to get around an app's licence or DRM.
