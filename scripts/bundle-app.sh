#!/usr/bin/env bash
# Assemble a MomentTally.app bundle from the SwiftPM release build.
#
# The bundle ships under the Moment Tally identity (#44); target and binary
# are also named MomentTally since the rename, so the copy is 1:1.
#
# Two variants (#115):
#   direct  (default) dist/MomentTally.app — Sparkle + bundled CLI, signed by
#           sign-app.sh with Developer ID and notarized.
#   mas     dist/mas/MomentTally.app — the Mac App Store build: no Sparkle
#           (the store owns updates; shipping an updater is a rejection),
#           no bundled CLI (a cask concept the store can't install), and
#           the store-only Info.plist tweaks. Signed + packaged by
#           package-mas.sh; App Review replaces notarization.
# Both variants carry the container migration manifest and are sandboxed at
# signing time — containment never diverges between channels.
#
# Env:
#   VERSION      marketing version (default: scripts/marketing-version.sh —
#                the tag on HEAD, else the next release, else git describe)
#   ARCHS        slices to build, space-separated (default: arm64 x86_64).
#                Set ARCHS=arm64 for a faster native-only dev bundle.
#   VARIANT      "direct" (default) or "mas".
#   BRAND_FONTS_DIR  licensed brand fonts to inject (default:
#                ~/.sfi/brand-assets/fonts; skipped when absent).
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_NAME="MomentTally"
VARIANT="${VARIANT:-direct}"
case "$VARIANT" in
    direct) APP="$ROOT/dist/$APP_NAME.app" ;;
    mas)    APP="$ROOT/dist/mas/$APP_NAME.app" ;;
    *) echo "error: VARIANT='$VARIANT' (supported: direct, mas)" >&2; exit 2 ;;
esac

VERSION="$("$ROOT/scripts/marketing-version.sh" "$ROOT")"
BUILD="$(git -C "$ROOT" rev-list --count HEAD)"

# The MAS variant builds with MOMENTTALLY_MAS=1 (Package.swift drops the
# Sparkle product and defines MAS_BUILD) in its own scratch path, so object
# files compiled with different flags never mix with the direct build's.
BUILD_ENV=()
BUILD_FLAGS=()
SCRATCH="$ROOT/.build"
if [[ "$VARIANT" == mas ]]; then
    BUILD_ENV=(MOMENTTALLY_MAS=1)
    SCRATCH="$ROOT/.build/mas"
    BUILD_FLAGS=(--scratch-path "$SCRATCH")
fi

# Universal binary (#114, #391): one `swift build` with every slice. The
# Swift Build backend — SwiftPM's default since the Swift 6.4 toolchain,
# and the only one that generates the string catalogs' symbols (#326) —
# links a universal binary itself when given several --arch flags, so the
# per-arch builds and the lipo stitch of the old native backend are gone.
# Products land in <scratch>/out/Products/Release whatever the arch list;
# ARCHS=arm64 still gives a faster native-only dev bundle.
ARCHS="${ARCHS:-arm64 x86_64}"
ARCH_FLAGS=()
for ARCH in $ARCHS; do ARCH_FLAGS+=(--arch "$ARCH"); done
# swift-build.sh is `swift build` plus the linked-SDK stamp (#408).
env ${BUILD_ENV[@]+"${BUILD_ENV[@]}"} \
    "$ROOT/scripts/swift-build.sh" --package-path "$ROOT" -c release "${ARCH_FLAGS[@]}" \
    ${BUILD_FLAGS[@]+"${BUILD_FLAGS[@]}"}
REL="$SCRATCH/out/Products/Release"

# The stamp guard (#408): every slice must read as linked against the SDK
# that built it. The fix in swift-build.sh leans on a swift-driver quirk a
# toolchain update can move; a binary stamped with the deployment target
# would ship the popover in compatibility mode, so stop here instead.
WANT_SDK=$(xcrun --sdk macosx --show-sdk-version)
for BIN in "$APP_NAME" $([[ "$VARIANT" == direct ]] && echo moment-tally-cli); do
    GOT_SDK=$(vtool -show-build "$REL/$BIN" | awk '$1 == "sdk" { print $2 }' | sort -u | tr '\n' ' ')
    if [[ "$GOT_SDK" != "$WANT_SDK " ]]; then
        echo "bundle-app: $BIN is stamped sdk ${GOT_SDK}but the SDK is $WANT_SDK (#408)" >&2
        exit 1
    fi
done

# Copy <product> to <dest>: the build already made it universal.
install_bin() {
    cp "$REL/$1" "$2"
}

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
install_bin "$APP_NAME" "$APP/Contents/MacOS/$APP_NAME"
if [[ "$VARIANT" == direct ]]; then
    # The scriptable CLI (#80) rides in the bundle under its user-facing name —
    # the SwiftPM product is moment-tally-cli to preserve the guard against a
    # case-insensitive .build collision with the app binary. Users get it on
    # PATH via the cask's binary stanza (or a manual symlink to
    # Contents/Helpers/moment-tally).
    # Direct-only: sandboxed store apps can't install CLI tools, so the cask
    # channel owns the CLI (#115).
    mkdir -p "$APP/Contents/Helpers"
    install_bin moment-tally-cli "$APP/Contents/Helpers/moment-tally"
    # Sparkle rides along for auto-update (#46) — SwiftPM drops the framework
    # next to the binary; the bundled binary reaches this copy via the
    # @executable_path/../Frameworks rpath set in Package.swift.
    mkdir -p "$APP/Contents/Frameworks"
    ditto "$REL/Sparkle.framework" "$APP/Contents/Frameworks/Sparkle.framework"
fi
cp "$ROOT/Resources/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"
# The container migration manifest (#115): on the first sandboxed launch,
# macOS reads Contents/Resources/container-migration.plist and moves the
# pre-sandbox data into the freshly created container. Both variants carry
# it — whichever channel a user upgrades through migrates their data.
cp "$ROOT/scripts/container-migration.plist" \
   "$APP/Contents/Resources/container-migration.plist"
# The SwiftPM resource bundles: the kit's (brand art, license texts, its
# string catalog) and the Mac shell's (its string catalog, #326). Bundle.kit
# and the generated string symbols look here: the Swift Build backend's
# Bundle.module accessor checks Bundle.main.resourceURL, which on the Mac
# is Contents/Resources.
ditto "$REL/MomentTally_MomentTallyKit.bundle" \
      "$APP/Contents/Resources/MomentTally_MomentTallyKit.bundle"
ditto "$REL/MomentTally_MomentTally.bundle" \
      "$APP/Contents/Resources/MomentTally_MomentTally.bundle"
# String catalogs (#326). Xcode's swift build compiles each
# Localizable.xcstrings into <lang>.lproj/Localizable.strings inside its
# resource bundle. The Command Line Tools' swift build copies the catalog
# raw, and Foundation does not read a raw catalog — the app would run in
# English whatever the user's language. Compile any raw catalog here when
# xcstringstool (full Xcode) is on the path; otherwise say so and ship
# English. (With the string symbols of #326 the app layers no longer
# build on the Command Line Tools at all, so this is belt and braces.)
while IFS= read -r -d '' catalog; do
    if xcrun --find xcstringstool >/dev/null 2>&1; then
        xcrun xcstringstool compile "$catalog" \
            --output-directory "$(dirname "$catalog")"
        rm "$catalog"
    else
        echo "warning: $catalog was not compiled (no xcstringstool on this" \
             "toolchain); the app ships English only" >&2
    fi
done < <(find "$APP/Contents/Resources" -name '*.xcstrings' -print0)
# Licensed brand fonts (PR #202): live in the private sfi/brand-assets repo —
# never in this one, which mirrors to public GitHub — and inject at bundle
# time when the build machine has a checkout. Brand.registerFonts() scans
# Contents/Resources/Fonts at launch and falls back to system faces when the
# directory is absent, so a mirror build still assembles a working app.
FONTS_DIR="${BRAND_FONTS_DIR:-$HOME/.sfi/brand-assets/fonts}"
if [[ -d "$FONTS_DIR" ]]; then
    mkdir -p "$APP/Contents/Resources/Fonts"
    find "$FONTS_DIR" -maxdepth 1 \( -name '*.otf' -o -name '*.ttf' \) \
        -exec cp {} "$APP/Contents/Resources/Fonts/" \;
    # Browser-downloaded fonts carry com.apple.quarantine (plus provenance
    # and friends), and App Store Connect rejects any quarantined file in a
    # submission (error 91109 — the same trap package-mas.sh strips off the
    # profile). Clear xattrs on the injected copies; nothing reads them.
    xattr -cr "$APP/Contents/Resources/Fonts"
    echo "Injected brand fonts from $FONTS_DIR"
fi
sed -e "s/@VERSION@/$VERSION/" -e "s/@BUILD@/$BUILD/" \
    "$ROOT/scripts/Info.plist.in" > "$APP/Contents/Info.plist"
# The languages the app declares (#326): English, the development region,
# plus every .lproj folder in its resource bundles — so adding a language
# to the catalogs is the whole step. English is listed by hand rather than
# read from the bundles: xcstringstool emits an .lproj per language that
# has *values*, and an entry keyed by its English text with no value (the
# App Intents exception) contributes none. Without
# CFBundleLocalizations the app bundle declares English alone, and a
# catalog nested in a resource bundle never resolves to another language,
# whatever the user asked for (verified with a German string, #326). The
# same key is what lists the app under System Settings › Language & Region
# › Applications once it has a second language.
/usr/libexec/PlistBuddy -c "Add :CFBundleLocalizations array" \
    "$APP/Contents/Info.plist"
{ echo en; find "$APP/Contents/Resources" -name '*.lproj' \
    -exec basename {} .lproj \; ; } | sort -u | while IFS= read -r lang; do
    /usr/libexec/PlistBuddy -c "Add :CFBundleLocalizations: string $lang" \
        "$APP/Contents/Info.plist"
done
if [[ "$VARIANT" == mas ]]; then
    # No Sparkle in the store build — its Info.plist keys go too (a feed URL
    # in a store binary would only confuse App Review).
    for key in SUFeedURL SUPublicEDKey SUEnableAutomaticChecks \
               SUEnableInstallerLauncherService; do
        /usr/libexec/PlistBuddy -c "Delete :$key" "$APP/Contents/Info.plist"
    done
    # (Export compliance needs nothing here anymore: Info.plist.in declares
    # ITSAppUsesNonExemptEncryption for every variant since #262.)
    # The store icon: App Store Connect extracts icons only from a compiled
    # asset catalog (CFBundleIconName + Assets.car) — the bare .icns that
    # serves the direct channel uploads fine but renders as the generic
    # placeholder in Transporter/ASC. Rebuild the catalog from the canonical
    # .icns at bundle time. actool ships with full Xcode, which only this
    # variant requires.
    ICON_SCRATCH="$(mktemp -d)"
    iconutil --convert iconset "$ROOT/Resources/AppIcon.icns" \
        --output "$ICON_SCRATCH/AppIcon.iconset"
    APPICONSET="$ICON_SCRATCH/Assets.xcassets/AppIcon.appiconset"
    mkdir -p "$APPICONSET"
    cp "$ICON_SCRATCH/AppIcon.iconset/"*.png "$APPICONSET/"
    printf '{"info":{"author":"xcode","version":1}}' \
        > "$ICON_SCRATCH/Assets.xcassets/Contents.json"
    cat > "$APPICONSET/Contents.json" <<'EOF'
{
  "images" : [
    { "filename" : "icon_16x16.png",     "idiom" : "mac", "scale" : "1x", "size" : "16x16" },
    { "filename" : "icon_16x16@2x.png",  "idiom" : "mac", "scale" : "2x", "size" : "16x16" },
    { "filename" : "icon_32x32.png",     "idiom" : "mac", "scale" : "1x", "size" : "32x32" },
    { "filename" : "icon_32x32@2x.png",  "idiom" : "mac", "scale" : "2x", "size" : "32x32" },
    { "filename" : "icon_128x128.png",   "idiom" : "mac", "scale" : "1x", "size" : "128x128" },
    { "filename" : "icon_128x128@2x.png","idiom" : "mac", "scale" : "2x", "size" : "128x128" },
    { "filename" : "icon_256x256.png",   "idiom" : "mac", "scale" : "1x", "size" : "256x256" },
    { "filename" : "icon_256x256@2x.png","idiom" : "mac", "scale" : "2x", "size" : "256x256" },
    { "filename" : "icon_512x512.png",   "idiom" : "mac", "scale" : "1x", "size" : "512x512" },
    { "filename" : "icon_512x512@2x.png","idiom" : "mac", "scale" : "2x", "size" : "512x512" }
  ],
  "info" : { "author" : "xcode", "version" : 1 }
}
EOF
    xcrun actool "$ICON_SCRATCH/Assets.xcassets" \
        --compile "$APP/Contents/Resources" \
        --platform macosx --minimum-deployment-target 14.0 \
        --app-icon AppIcon \
        --output-partial-info-plist "$ICON_SCRATCH/partial.plist" > /dev/null
    /usr/libexec/PlistBuddy -c "Add :CFBundleIconName string AppIcon" \
        "$APP/Contents/Info.plist"
    rm -rf "$ICON_SCRATCH"
fi
printf 'APPL????' > "$APP/Contents/PkgInfo"

echo "Built $APP ($VERSION, build $BUILD; ${ARCHS// /+}; $VARIANT)"
