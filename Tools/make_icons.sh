#!/bin/sh
# Regenerates every AppIcon size, and the README image, from docs/brand/icon.svg.
set -eu
here=$(cd "$(dirname "$0")" && pwd)
set_dir="$here/../Prune/Assets.xcassets/AppIcon.appiconset"
mkdir -p "$set_dir"
DEVELOPER_DIR=${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer} \
  xcrun swift "$here/make_icon.swift" "$here/../docs/brand/icon.svg" "$set_dir/icon_1024.png"
sips -z 256 256 "$set_dir/icon_1024.png" --out "$here/../docs/brand/icon.png" >/dev/null
for px in 16 32 64 128 256 512; do
  sips -z $px $px "$set_dir/icon_1024.png" --out "$set_dir/icon_$px.png" >/dev/null
done
