#!/bin/sh
# PROD-155: gives the icon fonts of a website build an address that changes with their content.
#
# Flutter fills the icon font of each build with only the icons that build uses, and always names it the same
# (assets/fonts/MaterialIcons-Regular.otf). A browser that had kept the previous build's font went on using it and
# drew nothing where a new icon should be. Here the font list the site reads first (FontManifest.json, never kept by
# the browser) gets "…Regular.otf?v=<checksum>": another font, another address, so the new one is downloaded.
#
# Usage: sh tool/stamp_web_fonts.sh <the build's assets folder>   (the Dockerfile runs it on every image)
set -eu
dir="$1"
manifest="$dir/FontManifest.json"
for font in fonts/MaterialIcons-Regular.otf packages/cupertino_icons/assets/CupertinoIcons.ttf; do
  grep -q "\"$font\"" "$manifest" || continue   # this build does not use it, or it is stamped already
  v=$(cksum < "$dir/$font" | cut -d' ' -f1)
  sed "s|\"$font\"|\"$font?v=$v\"|" "$manifest" > "$manifest.new"
  mv "$manifest.new" "$manifest"
done
# The build stops here if the icon font was not found: a site without this stamp shows blanks after an update.
grep -q 'MaterialIcons-Regular.otf?v=[0-9]' "$manifest"
