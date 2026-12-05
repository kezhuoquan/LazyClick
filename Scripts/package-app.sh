#!/bin/zsh
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
"$root/Scripts/version.sh" check
configuration="${CONFIGURATION:-release}"
if [[ -n "${CODESIGN_IDENTITY:-}" ]]; then
  identity="$CODESIGN_IDENTITY"
else
  # Use the certificate hash to avoid ambiguity when a keychain has duplicate names.
  identity="$(security find-identity -v -p codesigning 2>/dev/null | awk '/Apple Development:/{candidate=$2} END{print candidate}' || true)"
  identity="${identity:--}"
fi
app="$root/build/LazyClick.app"

bin_dir="$(swift build --package-path "$root" -c "$configuration" --show-bin-path)"
swift build --package-path "$root" -c "$configuration" --product LazyClick
CONFIGURATION="$configuration" "$root/Mic/build.sh"

rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" "$app/Contents/Library/LaunchDaemons"
cp "$bin_dir/LazyClick" "$app/Contents/MacOS/LazyClick"
cp "$root/Resources/Info.plist" "$app/Contents/Info.plist"
cp -R "$root/Resources/en.lproj" "$root/Resources/zh-Hans.lproj" "$app/Contents/Resources/"
icon_info="$root/build/AppIcon-Info.plist"
minimum_version="$(/usr/libexec/PlistBuddy -c 'Print :LSMinimumSystemVersion' "$root/Resources/Info.plist")"
xcrun actool --compile "$app/Contents/Resources" \
  --platform macosx \
  --minimum-deployment-target "$minimum_version" \
  --app-icon AppIcon \
  --standalone-icon-behavior all \
  --output-partial-info-plist "$icon_info" \
  "$root/Resources/AppIcon.icon" >/dev/null
/usr/libexec/PlistBuddy -c "Merge $icon_info" "$app/Contents/Info.plist"
rm "$icon_info"
cp "$root/Mic/build/LazyClickMicFeed" "$app/Contents/Resources/LazyClickMicFeed"
cp -R "$root/Mic/build/LazyClickMic.driver" "$app/Contents/Resources/LazyClickMic.driver"
cp "$root/Mic/com.kxq.LazyClick.micfeed.plist" "$app/Contents/Library/LaunchDaemons/com.kxq.LazyClick.micfeed.plist"
printf 'APPL????' > "$app/Contents/PkgInfo"

plutil -lint "$app/Contents/Info.plist"
plutil -lint "$app/Contents/Library/LaunchDaemons/com.kxq.LazyClick.micfeed.plist"

sign_args=(--force --sign "$identity")
if [[ "$identity" == "-" ]]; then
  print -u2 "未找到 Apple Development 证书，使用临时签名；重新编译后可能需要重新授权。"
  sign_args+=(--timestamp=none)
elif [[ "${HARDENED_RUNTIME:-0}" == "1" ]]; then
  sign_args+=(--options runtime)
else
  sign_args+=(--timestamp=none)
fi
codesign "${sign_args[@]}" "$app/Contents/Resources/LazyClickMicFeed"
codesign "${sign_args[@]}" "$app/Contents/Resources/LazyClickMic.driver"
codesign "${sign_args[@]}" "$app"
codesign --verify --strict --verbose=2 "$app"

print -r -- "$app"
