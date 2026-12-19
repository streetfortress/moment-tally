#!/usr/bin/env bash
# Decrypt one file of signing material.
#
# The provisioning profiles, the App Store Connect API key and the Sparkle
# EdDSA key live sops-encrypted in the private sfi/brand-assets repo, under
# signing/<name>.sops.json, next to the fonts the bundle step already
# injects. Any Mac whose age key is a recipient (see that repo's
# .sops.yaml) can release; nothing is kept in plaintext at rest, and nothing
# here depends on which machine imported what into its keychain.
#
# Usage: signing-material.sh <name> [<out-file>]
#   <name>  the file's name without .sops.json, e.g.
#           Moment_Tally_MAS_Distribution_Profile.provisionprofile
#   With no <out-file> the plaintext goes to stdout.
# Env:
#   MT_SIGNING_DIR  directory of the .sops.json files
#                   (default: ~/.sfi/brand-assets/signing)
set -euo pipefail

NAME="${1:?usage: signing-material.sh <name> [<out-file>]}"
OUT="${2:-}"
DIR="${MT_SIGNING_DIR:-$HOME/.sfi/brand-assets/signing}"
SRC="$DIR/$NAME.sops.json"

[[ -f "$SRC" ]] || {
    echo "signing-material: $SRC not found — clone sfi/brand-assets to" \
         "~/.sfi/brand-assets, or set MT_SIGNING_DIR" >&2
    exit 1
}
command -v sops >/dev/null || {
    echo "signing-material: sops not found (and this host's age key must be" \
         "a recipient of $SRC)" >&2
    exit 1
}

if [[ -n "$OUT" ]]; then
    sops decrypt --input-type json --output-type binary "$SRC" > "$OUT"
else
    sops decrypt --input-type json --output-type binary "$SRC"
fi
