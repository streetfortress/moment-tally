# swift build, plus the linked-SDK stamp the toolchain drops (#408): a bare
# `swift build` compiles the same code, but its popover renders in pre-26
# compatibility mode. See scripts/swift-build.sh.
build:
  scripts/swift-build.sh

run:
  ./.build/debug/MomentTally

demo:
  ./.build/debug/MomentTally --demo

# --- Strings (#326) ---

# The strings check: no user-facing literal in the Swift sources, and every
# catalog entry manual, English-valued and referenced by its generated
# symbol. CI runs the same script on Linux; the repo CLAUDE.md ("Strings")
# has the rule and the key convention.
strings:
  python3 scripts/check-strings.py

# --- iOS (#123) ---

# Regenerate ios/MomentTally.xcodeproj from ios/project.yml. The project is
# committed and the build recipes below do not regenerate it, so run this
# after editing the spec and commit the two together (xcodegen is
# deterministic for an unchanged spec: a clean tree stays clean). Version
# and build number are stamped at build time by the project's post-build
# script, not here. Deps: xcodegen; full Xcode.
#
# Invoked through its real path, not the PATH symlink: xcodegen looks for its
# SettingPresets at ../share/xcodegen relative to the binary it was *called
# as*, and nix-darwin's system profile links /bin but not /share/xcodegen
# (sfi/knowledge: nix-darwin-paths-to-link). Called via the symlink it prints
# "No base settings found" and emits a project with no Debug defaults — no
# ONLY_ACTIVE_ARCH, -O in Debug — whose x86_64 slice then fails to find the
# arm64-only package modules.
ios-project:
  "$(realpath "$(command -v xcodegen)")" generate --spec ios/project.yml --project ios --quiet

# A warning, never a failure: the spec changed after the last regenerate.
# mtime-based, so a fresh clone can't trip it and a stale one can't hide.
_ios-project-check:
  @if [ ios/project.yml -nt ios/MomentTally.xcodeproj/project.pbxproj ]; then \
    echo "warning: ios/project.yml is newer than the generated project — run 'just ios-project' and commit both" >&2; fi

# Build the iOS app for the simulator. Brand fonts inject from
# ~/.sfi/brand-assets/fonts when present (see ios/project.yml).
ios-build sim="iPhone 17 Pro": _ios-project-check
  xcodebuild -project ios/MomentTally.xcodeproj -scheme MomentTallyIOSApp \
    -destination 'platform=iOS Simulator,name={{sim}}' \
    -derivedDataPath .build/ios-dd build

# Install + launch on one simulator, booting it if needed. Named rather than
# simctl's `booted`: with several devices up (ios-matrix) `booted` resolves
# to an arbitrary one. Pass `--demo`-equivalent via:
# SIMCTL_CHILD_MOMENTTALLY_DEMO=1 just ios-run
ios-run sim="iPhone 17 Pro": ios-build
  xcrun simctl boot "{{sim}}" 2>/dev/null || true
  scripts/sim-appearance.sh "{{sim}}"
  xcrun simctl install "{{sim}}" \
    ".build/ios-dd/Build/Products/Debug-iphonesimulator/Moment Tally.app"
  xcrun simctl launch "{{sim}}" com.streetfortress.MomentTally

# The device layout matrix (#269), PolyPane-style: boot an iPhone, the iPad
# mini (standing in for the unfolded iPhone Duo until Xcode ships a Duo
# device type) and an iPad Pro, and tile one Device Hub window per device
# across the display. MT_MATRIX="A|B|C" picks other devices. Re-run to
# re-tile. See scripts/ios-matrix.sh for the Device Hub mechanics.
ios-matrix:
  scripts/ios-matrix.sh


# ios-matrix, then build once and install + launch on every booted
# simulator — the change on every size class at once. Simulators follow the
# Mac's appearance (scripts/sim-appearance.sh; MT_SIM_APPEARANCE overrides).
ios-matrix-run: ios-matrix ios-build
  #!/usr/bin/env bash
  set -euo pipefail
  app=".build/ios-dd/Build/Products/Debug-iphonesimulator/Moment Tally.app"
  scripts/sim-appearance.sh
  for udid in $(xcrun simctl list devices booted -j | python3 -c '
  import json, sys
  for devs in json.load(sys.stdin)["devices"].values():
      for d in devs: print(d["udid"])'); do
    xcrun simctl install "$udid" "$app"
    xcrun simctl launch "$udid" com.streetfortress.MomentTally
  done

ios-matrix-demo:
  SIMCTL_CHILD_MOMENTTALLY_DEMO=1 SIMCTL_CHILD_MOMENTTALLY_DEMO_ONBOARDED=1 just ios-matrix-run

# Demo mode for a Bitrig session. Bitrig launches with no environment and
# never offers the Demo scheme, so set the variables in the launchd of every
# booted Bitrig simulator: each app launched after this inherits them, until
# that simulator reboots. Run it after the simulator boots, before
# `bitrig preview`; `off` clears them. `tour` is demo mode with the
# onboarding left on: the demo defaults reset every launch, so the tour
# shows on every launch until `on` or `off`.
bitrig-demo mode="on":
  #!/usr/bin/env bash
  set -euo pipefail
  set_="$HOME/Library/Bitrig/Simulators"
  udids=$(xcrun simctl --set "$set_" list devices booted -j | python3 -I -c '
  import json, sys
  for devs in json.load(sys.stdin)["devices"].values():
      for d in devs: print(d["udid"], d["name"].replace(" ", "_"))')
  if [ -z "$udids" ]; then
    echo "No booted Bitrig simulator. Open the app's preview in Bitrig first." >&2
    exit 1
  fi
  while read -r udid name; do
    for var in MOMENTTALLY_DEMO MOMENTTALLY_DEMO_ONBOARDED; do
      if [ "{{mode}}" = off ] || { [ "{{mode}}" = tour ] && [ "$var" = MOMENTTALLY_DEMO_ONBOARDED ]; }; then
        xcrun simctl --set "$set_" spawn "$udid" launchctl unsetenv "$var"
      else
        xcrun simctl --set "$set_" spawn "$udid" launchctl setenv "$var" 1
      fi
    done
    echo "demo {{mode}}: ${name//_/ } ($udid)"
  done <<< "$udids"

# The core suite (MomentTallyCoreTests — everything free of the Mac
# executable) against an iOS simulator destination.
ios-test sim="iPhone 17 Pro": _ios-project-check
  xcodebuild test -project ios/MomentTally.xcodeproj -scheme CoreTests \
    -destination 'platform=iOS Simulator,name={{sim}}' \
    -derivedDataPath .build/ios-dd

# Build for, install on, and launch a plugged-in iPhone/iPad (first match
# from `xcrun devicectl list devices`, or pass its identifier). One-time
# device prep: unlock + Trust This Computer, then enable Settings › Privacy
# & Security › Developer Mode. Automatic signing registers the device and
# re-mints the profile on first build (needs the Xcode Apple ID session on
# this Mac).
ios-device device="": _ios-project-check
  #!/usr/bin/env bash
  set -euo pipefail
  id="{{device}}"
  if [[ -z "$id" ]]; then
    id=$(xcrun devicectl list devices 2>/dev/null | grep physical \
         | grep -oE '[0-9A-F]{8}(-[0-9A-F]{4}){3}-[0-9A-F]{12}' | head -1)
    [[ -n "$id" ]] || { echo "error: no physical device attached" >&2; exit 1; }
  fi
  xcodebuild -project ios/MomentTally.xcodeproj -scheme MomentTallyIOSApp \
    -destination "platform=iOS,id=$id" -derivedDataPath .build/ios-dd \
    -allowProvisioningUpdates -allowProvisioningDeviceRegistration build
  xcrun devicectl device install app --device "$id" \
    ".build/ios-dd/Build/Products/Debug-iphoneos/Moment Tally.app"
  xcrun devicectl device process launch --device "$id" \
    com.streetfortress.MomentTally

# The app icon is one SVG, Resources/AppIcon.svg — the tally motif with its
# glow on a full-bleed dark square — rendered two ways, with the same
# renderer (rsvg-convert + ImageMagick from nixpkgs). Both outputs are
# committed: the build has no renderer.

# The Mac's AppIcon.icns: the tile on the Big Sur+ icon grid (rounded,
# transparent margin), one vector render per size — scripts/make-icon.sh.
# Writes Resources/AppIcon.icns and the kit's copy.
mac-icon:
  scripts/make-icon.sh

# The iOS app icon: one opaque 1024px PNG (actool derives the rest). Alpha
# is stripped because App Store Connect rejects a transparent icon.
#
# The same SVG also renders the onboarding welcome page's motif (#355), so
# the first screen shows the icon's own marks: the backing square dropped,
# trimmed to the marks and their glow, into the kit's resources as
# IconMotif-dark/-light. The light render swaps the near-white outline for
# ink, which would vanish on a light page, as the original motif exports do.
ios-icon:
  #!/usr/bin/env sh
  set -eu
  nix shell nixpkgs#librsvg nixpkgs#imagemagick -c sh -c '
    set -eu
    svg=Resources/AppIcon.svg
    out=Sources/MomentTallyKit/Resources
    rsvg-convert -w 1024 -h 1024 -b "#17151a" "$svg" \
      | magick png:- -alpha off -strip ios/App/Assets.xcassets/AppIcon.appiconset/AppIcon.png
    motif() {
      sed -e "/<rect width=\"1024\" height=\"1024\"/d" -e "s/#f2edf9/$2/g" "$svg" \
        | rsvg-convert -w 1024 -h 1024 \
        | magick png:- -trim +repage -resize 384x384 -strip "$out/IconMotif-$1.png"
    }
    motif dark "#f2edf9"
    motif light "#2a2530"
  '

# Release-archive the iOS app for App Store Connect. Safe to run anywhere
# signing certs exist (nothing uploads); the archive lands in .build/. The
# scheme's archive action builds Release (xcodegen's default).
ios-archive: _ios-project-check
  xcodebuild archive -project ios/MomentTally.xcodeproj -scheme MomentTallyIOSApp \
    -destination 'generic/platform=iOS' -derivedDataPath .build/ios-dd \
    -archivePath .build/MomentTallyIOSApp.xcarchive -allowProvisioningUpdates

# Archive and upload to App Store Connect / TestFlight — the publish step,
# and the iOS counterpart of package-mas.sh (ios/ExportOptions.plist carries
# the store settings; destination=upload makes the export the upload). Needs
# the Xcode Apple ID session (whichever Mac holds it). Refuses to ship a
# describe-suffixed marketing version, which ASC rejects anyway: tag first
# (`just tag X.Y.Z`), draft the next release's notes (releases/X.Y.Z.md),
# or set VERSION=X.Y.Z — see scripts/marketing-version.sh.
ios-upload:
  #!/usr/bin/env bash
  set -euo pipefail
  v="$(scripts/marketing-version.sh)"
  if [[ ! "$v" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
    echo "error: version '$v' isn't X.Y.Z — tag first (just tag X.Y.Z), add releases/X.Y.Z.md, or set VERSION=X.Y.Z" >&2
    exit 1
  fi
  just ios-archive
  xcodebuild -exportArchive -archivePath .build/MomentTallyIOSApp.xcarchive \
    -exportOptionsPlist ios/ExportOptions.plist -exportPath dist/ios \
    -allowProvisioningUpdates

# --- Release assets (capture pipeline) ---

# Process raw demo-mode captures (captures/raw/) into distributable
# renditions in captures/out/, per captures/shots.yaml. Scene driving is the
# /capture skill's job (a capture host, 2x display) — see captures/README.md.
# Deps: brew install yq jq ffmpeg webp
process-captures:
  scripts/process-captures.sh

# Copy processed renditions into their consumer repos — readme-images/ here,
# and a dated worktree of the website repo (created from origin/main; the
# primary ~/primetime-website checkout is never written to) — and stamp
# provenance manifests in both. Pass a directory to override the destination.
export-captures *flags:
  scripts/export-captures.sh {{flags}}

# --- Distribution (#44) ---

# Assemble dist/MomentTally.app from a release build (arm64-only).
bundle:
  scripts/bundle-app.sh

# Sign the bundle for distribution: hardened runtime + secure timestamp + App
# Sandbox entitlements (#115), with Sparkle's nested executables signed first
# (see scripts/sign-app.sh).
# Run `just sign-dist "TraggoMenuApp Dev"` for a local pipeline check without
# the Developer ID cert (spctl will reject it, codesign --verify still passes).
# NB the sandbox activates for dev-signed builds too: the first launch moves
# real app data into ~/Library/Containers/com.streetfortress.MomentTally (see
# scripts/container-migration.plist).
sign-dist identity="Developer ID Application: Steven Fitzpatrick (2GY54R95TD)": bundle
  scripts/sign-app.sh dist/MomentTally.app "{{identity}}"

# Submit the signed bundle for notarization and staple the ticket. The zip is
# only the submission vehicle; the distributable is repacked post-staple by
# `just release`. One-time setup: xcrun notarytool store-credentials momenttally-notary
notarize profile="momenttally-notary":
  ditto -c -k --keepParent dist/MomentTally.app dist/notarize-upload.zip
  xcrun notarytool submit dist/notarize-upload.zip --keychain-profile {{profile}} --wait
  xcrun stapler staple dist/MomentTally.app

# Gatekeeper's verdict on the bundle (passes only once signed with a Developer
# ID cert and notarized; the dev cert is expected to fail here).
assess:
  spctl --assess --type execute --verbose dist/MomentTally.app


# Release-notes gate for `tag`: releases/<version>.md is the hand-written
# intro release.sh splices above the commit list. Missing file → ask; carrying
# on is fine (notes are then just the commit list), while declining touches
# the empty file — an untracked file release.sh's clean-tree preflight refuses,
# so a forgotten intro can't slip through half-remembered — and aborts before
# the tag exists. Write the intro, commit, and re-run.
_ensure_release_notes version:
  #!/usr/bin/env bash
  set -euo pipefail
  v="{{version}}"; v="${v#v}"
  intro="releases/$v.md"
  [[ -s "$intro" ]] && exit 0
  read -rp "$intro is missing — tag anyway with plain commit-list notes? [y/N] " ans
  [[ "$ans" =~ ^[Yy] ]] && exit 0
  touch "$intro"
  echo "created empty $intro — write the intro, commit, and re-run just tag" >&2
  exit 1

# Tag HEAD for release and push the tag. Accepts "1.2.3" or "v1.2.3" — any
# leading v is stripped before re-adding, so "vv1.2.3" can't happen. The final
# tag must match release.sh's preflight regex (vX.Y.Z, no prerelease/build).
# Fetches first (pruning tags deleted on the remote) and refuses to tag unless
# HEAD is exactly origin/main, so a stale checkout can't ship a release.
tag version: (_ensure_release_notes version)
  #!/usr/bin/env bash
  set -euo pipefail
  v="{{version}}"
  v="${v#v}"
  [[ "$v" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] \
      || { echo "error: 'v$v' is not vX.Y.Z semver" >&2; exit 1; }
  git fetch origin --tags --prune --prune-tags
  [[ "$(git rev-parse HEAD)" == "$(git rev-parse origin/main)" ]] \
      || { echo "error: HEAD is not at origin/main — pull first" >&2; exit 1; }
  git tag "v$v" && git push origin "v$v"

# --- Release (#45) ---

# Full pipeline from an exact vX.Y.Z tag on HEAD: build → sign → notarize →
# staple → package dist/MomentTally-<version>.zip → appcast → GitHub release on
# the public mirror → cask bump on sf1tzp/homebrew-tap. Pass --no-publish to
# stop after the appcast.
release *flags:
  scripts/release.sh {{flags}}

# --- Mac App Store variant (#115) ---

# Assemble dist/mas/MomentTally.app: the store build — sandboxed like the
# direct one, but with no Sparkle (the store owns updates), no bundled CLI
# (that stays a cask concept), and the store-only Info.plist keys.
bundle-mas:
  VARIANT=mas scripts/bundle-app.sh

# Sign the MAS bundle and wrap it in the signed installer .pkg that App Store
# Connect ingests (upload via Transporter). Needs the store cert pair — our
# installer cert carries Apple's older "3rd Party Mac Developer Installer"
# name — and the Mac App Store provisioning profile, decrypted from the
# sfi/brand-assets checkout (scripts/signing-material.sh; override with
# MAS_PROFILE=path/to/profile). App Review replaces notarization on this
# channel, so the pkg uploads as-is.
package-mas app_id="Apple Distribution" pkg_id="3rd Party Mac Developer Installer": bundle-mas
  scripts/package-mas.sh dist/mas/MomentTally.app "{{app_id}}" "{{pkg_id}}"
