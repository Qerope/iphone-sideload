# How it works

## Two ways to run

- **Background (launchd, every 60 seconds).** The watcher checks whether the iPhone is reachable. If it isn't, it exits. If it is, it looks at each app's signature timer and installs only when less than 2 days are left, or the app has never been installed.
- **On demand (menu bar).** The menu runs the watcher with `SIDELOAD_FORCE=1` and `SIDELOAD_ONLY=<app>`. This ignores the timer, the cooldown, and the Bonjour check. It installs right away. isideload reports if no iPhone is reachable.

## Finding the iPhone

The watcher looks for the phone in two places:

1. **USB:** `ioreg` reports an iPhone on the USB bus.
2. **Wi-Fi sync:** `dns-sd` browses for `_apple-mobdev2._tcp`, the Bonjour service that Finder and Xcode use. The phone advertises it only while Wi-Fi sync is on, the phone is on the same network, and it's awake. Advertisements can come and go, so the background check listens for 4 seconds, and a manual press doesn't check first at all.

Manual installs skip the Bonjour check and let isideload report the result, because usbmuxd keeps its own list of paired devices. In testing, a manual install found the phone on Wi-Fi when the Bonjour check had missed it. That's why manual presses are more reliable than the background check.

## The 7-day timer

Free Apple IDs sign each app for 7 days. The watcher records the time of each successful install in `~/.local/state/iphone-sideload/<app>.signed`. The next install is due when less than 2 days are left, at 5 days after the last one.

Repo apps also update on release: every 10 minutes (while the iPhone is reachable) the watcher asks GitHub for the newest release tag, and if it differs from the one it last installed (`<name>.version` in the state folder), it installs the new build right away, with the usual one-hour cooldown per version if it fails. While the iPhone is away and `PYD_SSH` is set, the watcher still fetches each new release and adds it to Pyd, so Pyd's Apps tab shows **Update** and the iPhone installs it on its own.

The timer is kept on the Mac, not read from the phone. If you install an app some other way, the watcher doesn't know, and it re-signs on its own schedule. Manual installs always reset the timer.

After a failed attempt, the watcher waits an hour (`<app>.tried`) before trying that app again. This stops a broken app from being retried every minute.

## Fetching the build

- **App repos:** the watcher runs the repo's `install-latest.sh` with `IPA_DIR` pointed at its own state folder. launchd jobs can't write to `~/Downloads` because of macOS privacy rules, so the `.ipa` goes to `~/.local/state/iphone-sideload/ipa/`.
- **Local IPAs:** the file is used as is. If you replace it in place, the next install uses the new file.

Some `install-latest.sh` scripts also install a Mac app, quit it if it's running, and run `brew upgrade`. Check your own scripts before you add them.

## Signing and installing

1. The watcher reads the Apple ID (account) and password from the Keychain item named by `KEYCHAIN_SERVICE`.
2. It runs `isideload-install <apple-id> <password> <ipa>`. isideload logs in to Apple, registers the app IDs, signs the app, and copies it to the iPhone over usbmuxd.
3. On success, it records the time and sends a notification.

## Anisette servers

Apple's login needs an "anisette" value that a remote server generates. The watcher tries the servers in `ANISETTE_URLS` in order. It moves on only when the error mentions anisette, so a wrong password or a 2FA problem doesn't cause a retry on the next server. If every server fails, it notifies you and stops the whole run.

## Fallback

If isideload fails for any other reason, the watcher opens the `.ipa` in Sideloadly and notifies you to click Start. This is the only manual step in the normal flow.

## Logs

- `~/.local/state/iphone-sideload/watch.log`: one line per decision and result. Start here.
- `~/.local/state/iphone-sideload/isideload.log`: isideload's full output.
- `~/.local/state/iphone-sideload/launchd.err`: errors from the background job itself.

## Pyd: the iPhone refreshes itself

With `PYD_SSH` set in the config (your Pyd server's SSH login), the watcher also:

1. **Shares the signing key** (see below).
2. **Adds each fetched `.ipa` to Pyd** (`docker exec -i pyd python admin.py add-ipa`), once per new build. It appears in Pyd › Devices › Apps on the iPhone.
3. **Uploads the iPhone's pairing file** while the phone is connected (at most once a day, and only when it changed). `scripts/pyd-pairing.py` reads it from usbmuxd, so no root and no extra tools are needed. Pyd keeps it encrypted, and the iPhone downloads it.

On the iPhone, Pyd's Apps tab signs through the Pyd server with your Apple ID (Impactor's `plumesign`, using the same anisette servers with failover) and installs through LocalDevVPN. It refreshes apps when fewer than 3 days are left. The Mac path still works as before, so whichever one gets there first renews the app.

**One signing certificate for both.** Apple limits how many development certificates a free account has, and both isideload and plumesign revoke an old one when they hit the limit, which stops the apps signed with it from opening. So the patched `isideload-install` signs under plumesign's machine name (`AltStore`), and the watcher shares its key with Pyd. After each install, it uploads the key (`admin.py set-signing-key`), and the server puts it where plumesign looks for it. Both sides then find and reuse the same certificate. If plumesign ever has to make a new certificate, the server keeps the new key and the watcher imports it into isideload's keychain entry before its next install. The key travels only over SSH, is stored encrypted on the server, and only its hash is kept in the watcher's state.

The first install after this change makes one new `AltStore` certificate (the old `isideload-minimal` one is no longer used). If the account is at its certificate limit, run `isideload-install` once in Terminal and choose which old certificate to revoke.
