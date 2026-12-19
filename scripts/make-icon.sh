#!/usr/bin/env bash
# Render Resources/AppIcon.svg — the one icon source, shared with
# `just ios-icon` — into the Mac's AppIcon.icns.
#
# The SVG is the full-bleed tile iOS wants (iOS masks the corners itself and
# App Store Connect rejects transparency). macOS wants the Big Sur+ icon
# grid instead: the tile on ~824/1024 of the canvas, rounded at ~22.5% of
# its side, with transparent margin around it — the Dock and Finder draw it
# as-is, so the shape is ours to supply. So each size renders the SVG at
# the tile's pixel size, masks the corners and pads to the canvas; one
# vector render per size, no downsampling of a master.
#
# Same renderer as the iOS icon (rsvg-convert + ImageMagick from nixpkgs):
# the motif's glow is an SVG filter, which NSImage's SVG support — the
# previous inline-Swift rasterizer — does not draw. The .icns is committed
# twice, for the bundle (Resources/, bundle-app.sh copies it) and for the
# kit (Sources/MomentTallyKit/Resources/, where Brand.appIcon reads it for an
# unbundled `swift build` run); CI never runs this. Re-run after editing the
# SVG, with `just mac-icon`.
set -euo pipefail

# The renderer comes from nixpkgs, as for `just ios-icon`: re-run under
# `nix shell` when the tools are not already on PATH.
if ! command -v rsvg-convert >/dev/null || ! command -v magick >/dev/null; then
    exec nix shell nixpkgs#librsvg nixpkgs#imagemagick -c "$0" "$@"
fi

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SVG="$ROOT/Resources/AppIcon.svg"
ICNS="$ROOT/Resources/AppIcon.icns"
KIT_ICNS="$ROOT/Sources/MomentTallyKit/Resources/AppIcon.icns"
WORK="$(mktemp -d -t make-icon)"
trap 'rm -rf "$WORK"' EXIT
SET="$WORK/AppIcon.iconset"
mkdir -p "$SET"

# render <canvas px> <out.png>: the tile is 824/1024 of the canvas, its
# corner radius 185.4/824 of the tile (Apple's template values).
render() {
    local px="$1" out="$2"
    local tile radius
    tile="$(awk -v p="$px" 'BEGIN { printf "%d", p * 824 / 1024 + 0.5 }')"
    radius="$(awk -v t="$tile" 'BEGIN { printf "%.3f", t * 185.4 / 824 }')"
    rsvg-convert -w "$tile" -h "$tile" "$SVG" > "$WORK/tile.png"
    # White shape on black: CopyOpacity reads the mask's intensity as alpha.
    magick -size "${tile}x${tile}" xc:black -fill white \
        -draw "roundrectangle 0,0 $((tile - 1)),$((tile - 1)) $radius,$radius" \
        "$WORK/mask.png"
    # -compose is sticky: reset it to Over before -extent, or the pad onto
    # the transparent canvas copies opacity too and the tile comes out black.
    magick "$WORK/tile.png" "$WORK/mask.png" \
        -alpha off -compose CopyOpacity -composite -compose Over \
        -background none -gravity center -extent "${px}x${px}" \
        -strip "$out"
}

for s in 16 32 128 256 512; do
    render "$s" "$SET/icon_${s}x${s}.png"
    render "$((s * 2))" "$SET/icon_${s}x${s}@2x.png"
done

iconutil -c icns "$SET" -o "$ICNS"
cp "$ICNS" "$KIT_ICNS"
echo "Wrote $ICNS and $KIT_ICNS"
