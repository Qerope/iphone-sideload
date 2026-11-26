#!/usr/bin/env bash
# Quick install: moves this clone to the latest GitHub release and runs install.sh.
#   ./install-latest.sh            # latest release
#   ./install-latest.sh v1.0.2     # a specific release
# Refuses to run with uncommitted changes. Afterwards the clone is on a detached release tag;
# run `git checkout main` to go back to development.
set -euo pipefail

REPO="Qerope/iphone-sideload"
cd "$(dirname "$0")"

step() { printf '\n\033[1m==> %s\033[0m\n' "$1"; }
fail() { printf '\033[31mError: %s\033[0m\n' "$1" >&2; exit 1; }

command -v gh >/dev/null || fail "GitHub CLI (gh) is not installed: brew install gh"
[[ -z "$(git status --porcelain)" ]] || fail "Uncommitted changes; commit or stash them first"

step "Finding the release"
TAG="${1:-}"
if [[ -z "$TAG" ]]; then
  TAG=$(gh release view --repo "$REPO" --json tagName --jq .tagName) || fail "No release found in $REPO"
else
  TAG="v${TAG#v}"
fi
echo "Release: $TAG"

step "Checking out $TAG"
git fetch --tags --quiet origin
git rev-parse "$TAG" >/dev/null 2>&1 || fail "Tag $TAG not found"
git checkout --quiet "$TAG"

step "Installing"
./install.sh
