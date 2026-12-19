#!/usr/bin/env bash
# Mac App Store packaging (#115): sign the MAS bundle and wrap it in a signed
# installer .pkg for upload to App Store Connect (Transporter, or
# `xcrun altool --upload-package`). The store pipeline differs from the
# Developer ID one (sign-app.sh) on every axis:
#
#   certificates  "Apple Distribution" signs the app, "Mac Installer
#                 Distribution" signs the .pkg — neither is the Developer ID
#                 pair, and notarytool plays no part: App Review replaces
#                 notarization for store builds.
#   entitlements  scripts/MomentTally-MAS.entitlements, plus the two App Store
#                 identity keys injected here (com.apple.application-identifier
#                 = TEAMID.bundle-id, com.apple.developer.team-identifier) —
#                 the store requires them and validates both against the
#                 embedded provisioning profile.
#   runtime       no --options runtime: hardened runtime is a notarization
#                 concept; store builds rely on the sandbox alone (this is
#                 what Xcode does for App Store archives too).
#   profile       a "Mac App Store" provisioning profile must ride at
#                 Contents/embedded.provisionprofile. It comes sops-encrypted
#                 from the private sfi/brand-assets repo
#                 (scripts/signing-material.sh); MAS_PROFILE overrides with a
#                 plaintext path.
#
# No nested code to sign: the MAS bundle has no frameworks, XPC services, or
# helpers — one codesign of the outer bundle covers everything.
#
# Usage: package-mas.sh <app-bundle> [<app-identity>] [<installer-identity>]
# Env:
#   TEAM_ID      Apple Developer team (default: 2GY54R95TD)
#   MAS_PROFILE  path to a plaintext Mac App Store .provisionprofile
#                (default: decrypted from ~/.sfi/brand-assets/signing — see
#                signing-material.sh and its MT_SIGNING_DIR)
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP="$1"
# Full identity names carry "…: Name (TEAMID)"; the prefix is enough for
# codesign to find the cert once it exists in the keychain. Our installer
# cert carries Apple's older "3rd Party Mac Developer Installer" name, not
# the portal's "Mac Installer Distribution" label — match what
# `security find-identity -v` shows.
APP_IDENTITY="${2:-Apple Distribution}"
PKG_IDENTITY="${3:-3rd Party Mac Developer Installer}"
TEAM_ID="${TEAM_ID:-2GY54R95TD}"

BUNDLE_ID="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$APP/Contents/Info.plist")"
VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$APP/Contents/Info.plist")"

# Scratch for the throwaway copies — the entitlements with the identity keys
# (below) and the decrypted profile; gone on exit.
SCRATCH="$(mktemp -d -t package-mas)"
trap 'rm -rf "$SCRATCH"' EXIT
ENTITLEMENTS="$SCRATCH/entitlements.plist"

# The profile is not optional: App Store Connect rejects a submission with
# no Contents/embedded.provisionprofile, and a MAS build without one is
# never what a `just package-mas` wanted. An explicit MAS_PROFILE wins (a
# bad path fails hard at the cp); otherwise decrypt the store profile from
# the brand-assets checkout, and fail if that is missing too.
if [[ -z "${MAS_PROFILE:-}" ]]; then
    MAS_PROFILE="$SCRATCH/embedded.provisionprofile"
    "$ROOT/scripts/signing-material.sh" \
        Moment_Tally_MAS_Distribution_Profile.provisionprofile "$MAS_PROFILE"
fi
cp "$MAS_PROFILE" "$APP/Contents/embedded.provisionprofile"
# A browser-downloaded profile carries com.apple.quarantine, which App
# Store Connect rejects anywhere in a submission (error 91109) — and cp
# propagates it (or, when overwriting, keeps the destination's old
# xattrs, since the inode survives). Clear them on the copy.
xattr -c "$APP/Contents/embedded.provisionprofile"

# The MAS entitlements plus the team-specific identity keys, injected into
# the throwaway copy so the checked-in file stays team-free.
cp "$ROOT/scripts/MomentTally-MAS.entitlements" "$ENTITLEMENTS"
/usr/libexec/PlistBuddy \
    -c "Add :com.apple.application-identifier string $TEAM_ID.$BUNDLE_ID" \
    -c "Add :com.apple.developer.team-identifier string $TEAM_ID" \
    "$ENTITLEMENTS"

codesign --force --timestamp --sign "$APP_IDENTITY" \
         --entitlements "$ENTITLEMENTS" "$APP"
codesign --verify --strict --verbose=2 "$APP"

# productbuild wraps the .app in the installer package the store ingests —
# store apps upload as .pkg, not .zip/.dmg; /Applications is where the
# store installs it.
PKG="$ROOT/dist/$(basename "$APP" .app)-$VERSION-mas.pkg"
productbuild --component "$APP" /Applications --sign "$PKG_IDENTITY" "$PKG"
echo "Packaged $PKG ($BUNDLE_ID $VERSION, team $TEAM_ID)"
