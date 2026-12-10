#!/usr/bin/env bash
# Print the marketing version (CFBundleShortVersionString) for a build of
# this checkout. One source for both shells: bundle-app.sh stamps the Mac
# app with it, the iOS project's "Stamp version from git" phase the iOS app.
#
# In order:
#   1. $VERSION, when set (a leading v is stripped).
#   2. The vX.Y.Z tag on HEAD, for a release build.
#   3. The next release: the newest releases/X.Y.Z.md, when it is ahead of
#      the last tag. Drafting a release's notes (which `just tag` asks for
#      anyway) is what names the version it ships as, so a TestFlight or
#      App Store upload from an untagged commit gets a version App Store
#      Connect accepts — Bitrig's uploader has no way to pass $VERSION.
#   4. `git describe --tags` (1.2.2-39-gabc1234) for an ordinary dev build,
#      or 0.0.0 before any tag.
#
# Usage: marketing-version.sh [repo-root]   (default: this script's repo)
set -euo pipefail

ROOT="${1:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"

if [[ -n "${VERSION:-}" ]]; then
    echo "${VERSION#v}"
    exit 0
fi

if tag="$(git -C "$ROOT" describe --tags --exact-match 2>/dev/null)"; then
    echo "${tag#v}"
    exit 0
fi

last="$(git -C "$ROOT" describe --tags --abbrev=0 2>/dev/null || echo v0.0.0)"
last="${last#v}"
next="$(find "$ROOT/releases" -maxdepth 1 -name '*.md' -exec basename {} .md \; 2>/dev/null \
    | grep -E '^[0-9]+\.[0-9]+\.[0-9]+$' | sort -V | tail -n 1 || true)"
if [[ -n "$next" && "$next" != "$last" \
      && "$(printf '%s\n%s\n' "$last" "$next" | sort -V | tail -n 1)" == "$next" ]]; then
    echo "$next"
    exit 0
fi

described="$(git -C "$ROOT" describe --tags 2>/dev/null || echo 0.0.0)"
echo "${described#v}"
