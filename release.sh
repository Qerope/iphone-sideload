#!/usr/bin/env bash
# Commits, tags, and publishes a GitHub release of iphone-sideload. The release carries the menu
# bar app as a zip. The scripts themselves are the release's source, which GitHub attaches.
#   ./release.sh                   # next patch version
#   ./release.sh 1.2.0 -m "msg"    # specific version and commit message
#   ./release.sh --local           # build the zip only; no commit, tag, push, or release
set -euo pipefail

REPO="Qerope/iphone-sideload"
APP_NAME="Sideload Menu"
cd "$(dirname "$0")"

VERSION=""; MESSAGE=""; LOCAL=0
while [[ $# -gt 0 ]]; do
  case "$1" in
    -m|--message) MESSAGE="$2"; shift 2 ;;
    --local) LOCAL=1; shift ;;
    *) VERSION="${1#v}"; shift ;;
  esac
done

step() { printf '\n\033[1m==> %s\033[0m\n' "$1"; }
fail() { printf '\033[31mError: %s\033[0m\n' "$1" >&2; exit 1; }

command -v swiftc >/dev/null || fail "swiftc is required (xcode-select --install)"
if (( ! LOCAL )); then
  gh api user --silent >/dev/null 2>&1 || fail "Run: gh auth login"
  git fetch --tags --quiet origin 2>/dev/null || true
fi

if [[ -z "$VERSION" ]]; then
  LATEST=$(git tag --list 'v*.*.*' --sort=-v:refname | head -1)
  if [[ -z "$LATEST" ]]; then VERSION="1.0.0"
  else IFS=. read -r A B C <<< "${LATEST#v}"; VERSION="$A.$B.$((C + 1))"; fi
fi
TAG="v$VERSION"

step "Building $APP_NAME $TAG"
WORK=$(mktemp -d); trap 'rm -rf "$WORK"' EXIT
APP="$WORK/$APP_NAME.app"
mkdir -p "$APP/Contents/MacOS"
cp menu/Info.plist "$APP/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $VERSION" "$APP/Contents/Info.plist"
swiftc -O menu/main.swift -o "$APP/Contents/MacOS/SideloadMenu"
codesign --force --sign - "$APP"
ZIP="$PWD/build/Sideload-Menu-$TAG.zip"
mkdir -p build && rm -f "$ZIP"
ditto -c -k --keepParent "$APP" "$ZIP"
echo "Zip: $ZIP"

if (( LOCAL )); then
  echo "Local build only; nothing committed, tagged, or published."
  exit 0
fi

if [[ -n "$(git status --porcelain)" ]]; then
  step "Committing"
  git add -A
  git commit -q -m "${MESSAGE:-Release $TAG}"
fi
git rev-parse "$TAG" >/dev/null 2>&1 && fail "$TAG already exists"

step "Publishing $TAG"
git tag -a "$TAG" -m "$TAG"
git push -u origin HEAD
git push origin "$TAG"
gh release create "$TAG" "$ZIP" --repo "$REPO" --title "iPhone Sideload $TAG" --generate-notes
