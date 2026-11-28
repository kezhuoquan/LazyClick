#!/bin/zsh
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
icon="$root/Resources/AppIcon.icon"
ictool="$(dirname "$(xcode-select -p)")/Applications/Icon Composer.app/Contents/Executables/ictool"
if [[ ! -x "$ictool" ]]; then
  print -u2 "需要 Xcode 27 或更高版本自带的 Icon Composer。"
  exit 1
fi

"$ictool" "$icon" \
  --export-image --output-file "$root/Resources/AppIcon.png" \
  --platform macOS --rendition Default --width 1024 --height 1024 --scale 1 \
  --design-generation 27 >/dev/null
"$ictool" "$icon" \
  --export-image --output-file "$root/Resources/AppIcon-Dark.png" \
  --platform macOS --rendition Dark --width 1024 --height 1024 --scale 1 \
  --design-generation 27 >/dev/null

work="$(mktemp -d "${TMPDIR:-/tmp}/LazyClick-AppIcon.XXXXXX")"
trap 'rm -rf "$work"' EXIT
iconset="$work/AppIcon.iconset"
mkdir -p "$iconset"
for size in 16 32 128 256 512; do
  retina_size=$((size * 2))
  sips -z "$size" "$size" "$root/Resources/AppIcon.png" --out "$iconset/icon_${size}x${size}.png" >/dev/null
  sips -z "$retina_size" "$retina_size" "$root/Resources/AppIcon.png" --out "$iconset/icon_${size}x${size}@2x.png" >/dev/null
done

iconutil -c icns "$iconset" -o "$root/Resources/AppIcon.icns"
print -r -- "$root/Resources/AppIcon.png"
print -r -- "$root/Resources/AppIcon-Dark.png"
print -r -- "$root/Resources/AppIcon.icns"
