# Troubleshooting

Start with the log: `~/.local/state/iphone-sideload/watch.log`. The line for the app tells you which step failed.

## "No iPhone found"

- Plug the iPhone in with a cable, or check that it's on the same Wi-Fi as the Mac.
- For Wi-Fi, open **Finder**, select the iPhone in the sidebar, and turn on **Show this iPhone when on Wi-Fi**.
- Unlock the phone and keep it awake while you press the button. Wi-Fi advertisements come and go, so a press can take a few tries.
- Check that the Mac is online: `dns-sd -B _apple-mobdev2._tcp local.` should print an `Add` line for the phone. If it prints nothing after 30 seconds, the phone isn't advertising.

## "Apple login servers are all unreachable"

The anisette servers are third-party and go down.

1. Check each one: `curl -sS -m 10 -o /dev/null -w "%{http_code}\n" https://ani.stikstore.app/v3/client_info` (expect `200`).
2. Edit `ANISETTE_URLS` in `config.sh` to put a working server first, or add one.
3. Run the install again.

## "Failed to log in" / "Enter the correct password"

- The Keychain password is wrong or out of date. Update it:
  ```sh
  security add-generic-password -U -s sideload-apple -a "<your-apple-id>" -w
  ```
- Check the account name: `security find-generic-password -s sideload-apple` prints it as `"acct"`.
- Apple may lock the account after repeated wrong passwords. Sign in at appleid.apple.com to unlock it before retrying.

## 2FA asks for a code every time

isideload normally keeps the login session between runs. If it asks every time, the session isn't saved. Check that the Keychain item created by isideload's storage exists, and that the Mac can unlock the login keychain when the job runs.

## "Operation not permitted" when copying a file

macOS blocks background jobs from writing to `~/Downloads`. The watcher downloads to its own state folder, so this only happens with a local IPA you copy into a protected folder. Move the file to a folder the job can read, or grant access in **System Settings > Privacy & Security > Files and Folders**.

## App ID limit

A free Apple ID can register a limited number of app IDs per week. Errors about app IDs or "maximum" usually mean you've reached it. Wait for the limit to reset, or install fewer apps this week. Apps with extensions use more IDs.

## An install-latest.sh failed

The log shows its last lines. Run that script by hand from the app's folder to see the full error. Common causes: `gh` isn't logged in, the release has no `.ipa` asset, or the script's own dependencies are missing.

## Sideloadly opened by itself

isideload failed for a reason other than the servers or the device. Read `isideload.log` for the error. Sideloadly is only a fallback: click **Start** there, or fix the cause and run the install again.

## The menu is empty

The config has no apps, or it has a syntax error. Run `bash ~/.local/bin/sideload-watch.sh --list` in Terminal. It prints the app names, or the error.

## Background installs don't happen

- Check that the LaunchAgent is loaded: `launchctl print gui/$(id -u)/com.iphone-sideload.watch`.
- Check `launchd.err` in the state folder.
- The watcher acts only when less than 2 days are left on an app's timer. Use the menu, or set `SIDELOAD_FORCE=1`, to install now.
