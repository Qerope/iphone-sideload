#!/usr/bin/env bash
# iphone-sideload watcher. Installs your apps on an iPhone with a free Apple ID, using isideload.
#
# Run by launchd every minute (installs only when the iPhone is reachable and a signature is
# close to expiring, or a repo app has a newer GitHub release) and by the menu bar app on demand (SIDELOAD_FORCE=1).
#
#   sideload-watch.sh --list          print the configured app names, one per line
#   SIDELOAD_FORCE=1                  install now, ignoring the timer and the Bonjour check
#   SIDELOAD_ONLY=<name>              limit a run to one app
#
# Config: ~/.config/iphone-sideload/config.sh (see config.example.sh).
set -uo pipefail

CONFIG="${SIDELOAD_CONFIG:-$HOME/.config/iphone-sideload/config.sh}"
[[ -f "$CONFIG" ]] || { echo "No config at $CONFIG. Run install.sh first." >&2; exit 1; }
# shellcheck source=/dev/null
source "$CONFIG"
ISIDELOAD_BIN="${SIDELOAD_BIN:-$ISIDELOAD_BIN}"   # set by an app that bundles its own isideload (Pyd)

PERIOD=$((7 * 86400))          # free Apple ID signature lifetime
MIN_LEFT=$((2 * 86400))        # re-sign when less than this is left
COOLDOWN=3600                  # after an attempt, wait before trying the same app again
INSTALL_LIMIT=900               # stop an isideload run after this long (it can hang when the iPhone drops off Wi-Fi)
FETCH_LIMIT=600                 # same for downloading a build
RELEASE_CHECK=600              # how often to ask GitHub whether a repo app has a newer release
STATE="$HOME/.local/state/iphone-sideload"; mkdir -p "$STATE"
FORCE="${SIDELOAD_FORCE:-}"; ONLY="${SIDELOAD_ONLY:-}"
STOPPED=""                     # set when a problem affects every app (no iPhone, no login server)
iout=""; irc=0; now=$(date +%s)

log() { echo "$(date '+%F %T') $*" >> "$STATE/watch.log"; }
notify() { osascript -e "display notification \"$2\" with title \"$1\"" >/dev/null 2>&1; }
read_stamp() { cat "$STATE/$1" 2>/dev/null || echo 0; }

# Names of every configured app: repo folder names, then local IPA names.
app_names() {
  local r e
  for r in ${APP_REPOS[@]+"${APP_REPOS[@]}"}; do basename "$r"; done
  for e in ${LOCAL_IPAS[@]+"${LOCAL_IPAS[@]}"}; do echo "${e%%=*}"; done
}
if [[ "${1:-}" == "--list" ]]; then app_names; exit 0; fi

# Run isideload-install, rotating through the anisette servers while they are unreachable.
# Sets iout (combined output) and irc (exit status).
# Whether the last isideload run failed to reach its anisette server (its normal logs also mention "anisette").
anisette_failed() { grep -qiE 'failed to [a-z ]*anisette|anisette server returned' <<< "$iout"; }
# The password goes in ISIDELOAD_PASSWORD (a bash prefix assignment, so it's never an argument): arguments
# show up in `ps` for every user on the Mac, while a process's environment is visible only to you and root.
install_ipa() {
  local acct="$1" pw="$2" ipa="$3" u keyenv=()
  if [[ -n "${PYD_SSH:-}" ]]; then
    pyd_key_pull
    keyenv=(PYD_KEY_NAME="$(printf %s "$acct" | shasum -a 256 | cut -c1-64)/key" PYD_KEY_EXPORT="$KEY_OUT")
    [[ -s "$KEY_IN" ]] && keyenv+=(PYD_KEY_IMPORT="$KEY_IN")
  fi
  for u in ${ANISETTE_URLS[@]+"${ANISETTE_URLS[@]}"}; do
    iout=$(ISIDELOAD_PASSWORD="$pw" env ${keyenv[@]+"${keyenv[@]}"} ANISETTE_URL="$u" timeout "$INSTALL_LIMIT" "$ISIDELOAD_BIN" "$acct" - "$ipa" 2>&1); irc=$?
    printf '%s\n' "$iout" >> "$STATE/isideload.log"
    # A dropped connection to the iPhone mid-transfer (common over Wi-Fi) is worth one more try.
    if (( irc != 0 )) && [[ "$iout" == *"device socket io failed"* ]]; then
      log "connection to the iPhone dropped during the transfer; trying once more"
      iout=$(ISIDELOAD_PASSWORD="$pw" env ${keyenv[@]+"${keyenv[@]}"} ANISETTE_URL="$u" timeout "$INSTALL_LIMIT" "$ISIDELOAD_BIN" "$acct" - "$ipa" 2>&1); irc=$?
      printf '%s\n' "$iout" >> "$STATE/isideload.log"
    fi
    if (( irc == 0 )) || ! anisette_failed; then break; fi
    log "anisette server $u unreachable; trying the next one"
  done
  if [[ -n "${PYD_SSH:-}" ]] && (( irc == 0 )); then
    [[ "$iout" == *"Imported the signing key from Pyd"* ]] && { rm -f "$KEY_IN"; log "using Pyd's signing key"; }
    pyd_key_push
  fi
}

# Pyd integration (PYD_SSH): hand each fetched .ipa to the Pyd server, so the iPhone's Apps tab can re-sign
# it on the phone itself, and keep the phone's pairing file there. Best effort: never blocks a Mac install.
pyd_ssh() { ssh -o BatchMode=yes -o ConnectTimeout=10 "$PYD_SSH" "$@"; }
pyd_push_ipa() {
  local name="$1" ipa="$2" sha
  [[ -n "${PYD_SSH:-}" ]] || return 0
  sha=$(shasum -a 256 "$ipa" | cut -d' ' -f1)
  [[ "$(cat "$STATE/$name.pyd" 2>/dev/null)" == "$sha" ]] && return 0
  if out=$(pyd_ssh "docker exec -i pyd python admin.py add-ipa" < "$ipa" 2>&1); then
    echo "$sha" > "$STATE/$name.pyd"; log "$name: added to Pyd ($out)"
  else
    log "$name: couldn't add to Pyd: $(echo "$out" | tail -1)"
  fi
}
# One development certificate for both signers. isideload-install (patched) signs as "AltStore", plumesign's
# machine name, and its key is shared with the Pyd server, so neither side creates a second certificate or
# revokes the other's. After an install the Mac uploads its key; when plumesign had to make a new certificate,
# Pyd's newer key is imported here before the next install. Only key hashes are kept in $STATE.
KEY_IN=$(mktemp); KEY_OUT=$(mktemp); chmod 600 "$KEY_IN" "$KEY_OUT"
trap 'rm -f "$KEY_IN" "$KEY_OUT"; [[ -n "${LOCKED:-}" ]] && rm -f "$STATE/run.pid"' EXIT
KEY_PULLED=""
key_hash() { tail -n +2 "$1" | head -1 | tr -d '[:space:]' | shasum -a 256 | cut -d' ' -f1; }
pyd_key_pull() {
  [[ -n "$KEY_PULLED" ]] && return 0
  KEY_PULLED=1; : > "$KEY_IN"
  local k
  k=$(pyd_ssh "docker exec pyd python admin.py get-signing-key" 2>/dev/null) || return 0
  [[ "$(sed -n 3p <<< "$k")" == pyd ]] || return 0              # only keys plumesign made need importing
  printf '%s\n' "$k" > "$KEY_IN"
  [[ "$(key_hash "$KEY_IN")" == "$(cat "$STATE/pyd-key" 2>/dev/null)" ]] && : > "$KEY_IN" && return 0
  sed -n 2p <<< "$k" > "$KEY_IN"                                # isideload wants just the base64 key
}
pyd_key_push() {
  [[ -s "$KEY_OUT" ]] || return 0
  local h; h=$(key_hash "$KEY_OUT")
  [[ "$h" == "$(cat "$STATE/pyd-key" 2>/dev/null)" ]] && return 0
  if out=$(pyd_ssh "docker exec -i pyd python admin.py set-signing-key" < "$KEY_OUT" 2>&1); then
    echo "$h" > "$STATE/pyd-key"; log "Pyd: $out"
  else
    log "couldn't share the signing key with Pyd: $(echo "$out" | tail -1)"
  fi
  : > "$KEY_OUT"
}
# Tells Pyd this build is on the iPhone and when it was signed, so its Apps tab shows the expiry and stays in step.
pyd_mark_installed() {
  [[ -n "${PYD_SSH:-}" ]] || return 0
  pyd_ssh "docker exec pyd python admin.py mark-installed $(shasum -a 256 "$1" | cut -d' ' -f1) $now" >/dev/null 2>&1 \
    || log "couldn't tell Pyd about the install"
}
pyd_push_pairing() {
  local p sha
  [[ -n "${PYD_SSH:-}" ]] || return 0
  (( now - $(read_stamp pyd-pairing.tried) < 86400 )) && return 0
  p=$(mktemp); trap 'rm -f "$p"' RETURN
  python3 "$(dirname "$0")/pyd-pairing.py" > "$p" 2>/dev/null || return 0      # no iPhone on USB right now
  echo "$now" > "$STATE/pyd-pairing.tried"
  sha=$(shasum -a 256 "$p" | cut -d' ' -f1)
  [[ "$(cat "$STATE/pyd-pairing" 2>/dev/null)" == "$sha" ]] && return 0
  if pyd_ssh "docker exec -i pyd python admin.py set-pairing" < "$p" >/dev/null 2>&1; then
    echo "$sha" > "$STATE/pyd-pairing"; log "uploaded the iPhone's pairing file to Pyd"
  else
    log "couldn't upload the pairing file to Pyd"
  fi
}

# Whether usbmuxd (what isideload connects through) has an iPhone right now, over USB or Wi-Fi.
# Prints the count; empty when it can't ask (no python3), so the caller falls back to Bonjour.
usbmux_devices() {
  xcode-select -p >/dev/null 2>&1 || return 0
  /usr/bin/python3 - <<'PY' 2>/dev/null
import socket, struct, plistlib
s = socket.socket(socket.AF_UNIX); s.settimeout(3); s.connect("/var/run/usbmuxd")
b = plistlib.dumps({"MessageType": "ListDevices", "ClientVersionString": "iphone-sideload", "ProgName": "iphone-sideload"})
s.sendall(struct.pack("<IIII", 16 + len(b), 1, 8, 1) + b)
n = struct.unpack("<I", s.recv(4))[0]; d = b""
while len(d) < n - 4: d += s.recv(n - 4 - len(d))
print(len(plistlib.loads(d[12:]).get("DeviceList", [])))
PY
}

# The newest release tag of a repo app (asked at most every RELEASE_CHECK seconds; cached in state).
latest_tag() {
  local name="$1" repo="$2" t
  if (( now - $(read_stamp "$name.checked") >= RELEASE_CHECK )); then
    echo "$now" > "$STATE/$name.checked"
    t=$(cd "$repo" && timeout 20 gh release view --json tagName --jq .tagName 2>/dev/null) && [[ -n "$t" ]] && echo "$t" > "$STATE/$name.latest"
  fi
  cat "$STATE/$name.latest" 2>/dev/null
}

# iPhone away: still hand new releases to Pyd, so the iPhone can update itself through Pyd's Apps tab.
stage_for_pyd() {
  [[ -n "${PYD_SSH:-}" ]] || return 0
  local r name latest out ipa
  for r in ${APP_REPOS[@]+"${APP_REPOS[@]}"}; do
    name=$(basename "$r"); latest=$(latest_tag "$name" "$r")
    [[ -n "$latest" && "$latest" != "$(cat "$STATE/$name.staged" 2>/dev/null)" ]] || continue
    echo "$latest" > "$STATE/$name.staged"
    out=$(IPA_DIR="$STATE/ipa" timeout "$FETCH_LIMIT" "$r/install-latest.sh" --no-launch 2>&1) || { log "$name: couldn't fetch $latest for Pyd"; continue; }
    ipa=$(echo "$out" | sed -n 's/^iOS app: \(.*\) (sideload.*/\1/p' | tail -1)
    [[ -f "$ipa" ]] && pyd_push_ipa "$name" "$ipa"
  done
}

# One run at a time: a long install can outlast the next minute's run, or a run started from the menu.
if kill -0 "$(cat "$STATE/run.pid" 2>/dev/null)" 2>/dev/null; then
  [[ -n "$FORCE" ]] && log "another run is in progress; skipped"
  exit 0
fi
echo $$ > "$STATE/run.pid"; LOCKED=1

# Background runs only act when the iPhone is reachable. usbmuxd is the real test (Bonjour under launchd is
# blocked by Local Network privacy, and sees iPhones usbmuxd can't use); Bonjour is the fallback without python3.
# (The " Add " match skips dns-sd's header line, which also names the service.)
if [[ -z "$FORCE" ]]; then
  n=$(usbmux_devices)
  if [[ -n "$n" ]]; then
    (( n > 0 )) || { stage_for_pyd; exit 0; }
  elif ! ioreg -p IOUSB -l -w0 2>/dev/null | grep -q '"USB Product Name" = "iPhone' \
     && ! timeout 4 dns-sd -B _apple-mobdev2._tcp local. 2>/dev/null | grep -q ' Add '; then
    stage_for_pyd; exit 0
  fi
fi
pyd_push_pairing

# One app. $1 name, $2 repo folder (empty for a local IPA), $3 local IPA path (empty for a repo).
# Returns 2 when the problem affects every app, so the caller stops.
run_app() {
  local name="$1" repo="$2" ipa="$3" left why out acct pw
  local latest="" have=""
  left=$(( $(read_stamp "$name.signed") + PERIOD - now ))
  if [[ -n "$repo" ]]; then
    latest=$(latest_tag "$name" "$repo"); have=$(cat "$STATE/$name.version" 2>/dev/null)
  fi
  local update=""; [[ -n "$latest" && -n "$have" && "$latest" != "$have" ]] && update=1
  if [[ -z "$FORCE" ]]; then
    (( left >= MIN_LEFT )) && [[ -z "$update" ]] && return 0     # still fresh and current
    (( now - $(read_stamp "$name.tried") < COOLDOWN )) && [[ "$(cat "$STATE/$name.tried-for" 2>/dev/null)" == "$latest" ]] && return 0
  fi
  echo "$now" > "$STATE/$name.tried"; echo "$latest" > "$STATE/$name.tried-for"

  why="$(( left / 3600 ))h left on signature"
  [[ -n "$update" ]] && why="new release $latest (have $have)"
  (( $(read_stamp "$name.signed") == 0 )) && why="never sideloaded"
  [[ -n "$FORCE" ]] && why="manual install requested"
  log "$name: $why; refreshing"

  if [[ -n "$repo" ]]; then
    # IPA_DIR: launchd jobs can't write to ~/Downloads (macOS privacy), so keep the .ipa in state.
    if ! out=$(IPA_DIR="$STATE/ipa" timeout "$FETCH_LIMIT" "$repo/install-latest.sh" --no-launch 2>&1); then
      log "$name: install-latest.sh failed: $(echo "$out" | tail -3 | tr '\n' ' ')"
      notify "iPhone: $name failed" "Could not fetch the latest build. See watch.log."
      return 0
    fi
    ipa=$(echo "$out" | sed -n 's/^iOS app: \(.*\) (sideload.*/\1/p' | tail -1)
    [[ -f "$ipa" ]] || { log "$name: no .ipa found in output"; return 0; }
  elif [[ ! -f "$ipa" ]]; then
    log "$name: local IPA not found: $ipa"
    notify "iPhone: $name" "IPA not found: $ipa"
    return 0
  fi

  pyd_push_ipa "$name" "$ipa"

  acct=$(security find-generic-password -s "$KEYCHAIN_SERVICE" 2>/dev/null | sed -n 's/.*"acct"<blob>="\(.*\)"/\1/p')
  pw=$(security find-generic-password -s "$KEYCHAIN_SERVICE" -w 2>/dev/null)
  if [[ -n "$acct" && -n "$pw" ]]; then
    install_ipa "$acct" "$pw" "$ipa"
  else
    iout="no Keychain item $KEYCHAIN_SERVICE"; irc=1
  fi

  if (( irc == 0 )); then
    echo "$now" > "$STATE/$name.signed"
    v=$(basename "$ipa" .ipa | grep -oE 'v[0-9][0-9A-Za-z.+-]*$') && echo "$v" > "$STATE/$name.version"
    pyd_mark_installed "$ipa"
    log "$name: installed on iPhone via isideload ($(basename "$ipa"))"
    notify "iPhone: $name installed" "$(basename "$ipa") is on your iPhone"
  elif [[ "$iout" == *"No devices found"* ]]; then
    log "$name: no iPhone reachable over USB or Wi-Fi"
    notify "iPhone Sideload" "No iPhone found. Connect it by USB or Wi-Fi and try again."
    return 2
  elif (( irc == 124 )); then
    log "$name: isideload stopped after $((INSTALL_LIMIT / 60)) minutes without finishing; will retry"
    notify "iPhone: $name" "The install stalled and was stopped. It will be retried."
    return 2
  elif anisette_failed; then
    log "$name: all anisette servers unreachable ($(echo "${ANISETTE_URLS[*]}"))"
    notify "iPhone Sideload" "Apple login servers are all unreachable. Try again later."
    return 2
  else
    log "$name: isideload failed (exit $irc); opening Sideloadly"
    open -a Sideloadly "$ipa"
    notify "iPhone: $name ready" "Click Start in Sideloadly to re-sign"
  fi
  return 0
}

for r in ${APP_REPOS[@]+"${APP_REPOS[@]}"}; do
  name=$(basename "$r")
  [[ -n "$ONLY" && "$name" != "$ONLY" ]] && continue
  run_app "$name" "$r" ""; (( $? == 2 )) && { STOPPED=1; break; }
done
if [[ -z "$STOPPED" ]]; then
  for e in ${LOCAL_IPAS[@]+"${LOCAL_IPAS[@]}"}; do
    name="${e%%=*}"; path="${e#*=}"
    [[ -n "$ONLY" && "$name" != "$ONLY" ]] && continue
    run_app "$name" "" "$path"; (( $? == 2 )) && { STOPPED=1; break; }
  done
fi

# Non-zero tells the menu app to stop chaining installs.
[[ -n "$STOPPED" ]] && exit 1
exit 0
