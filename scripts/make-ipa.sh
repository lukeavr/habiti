#!/bin/bash
# Packs the app from an unsigned archive into Habiti-unsigned.ipa (spec 12.6).
# An .ipa is just a zip file with the app inside a folder called Payload.
# Usage: scripts/make-ipa.sh build/Habiti.xcarchive build/Habiti-unsigned.ipa
set -euo pipefail

archive="$1"
output="$2"
app="$archive/Products/Applications/Habiti.app"

if [ ! -d "$app" ]; then
  echo "Habiti.app not found in $archive" >&2
  exit 1
fi

work="$(mktemp -d)"
mkdir -p "$work/Payload"
cp -R "$app" "$work/Payload/"
# The widgets need an App Group, which a free Apple ID can't sign (spec 12.6).
rm -rf "$work/Payload/Habiti.app/PlugIns"
rm -f "$output"
mkdir -p "$(dirname "$output")"
output_abs="$(cd "$(dirname "$output")" && pwd)/$(basename "$output")"
(cd "$work" && zip -qry "$output_abs" Payload)
rm -rf "$work"
echo "Created $output ($(du -h "$output" | cut -f1))"
