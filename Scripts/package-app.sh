#!/bin/zsh
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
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

rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$bin_dir/LazyClick" "$app/Contents/MacOS/LazyClick"
cp "$root/Resources/Info.plist" "$app/Contents/Info.plist"
printf 'APPL????' > "$app/Contents/PkgInfo"

plutil -lint "$app/Contents/Info.plist"

sign_args=(--force --sign "$identity")
if [[ "$identity" == "-" ]]; then
  print -u2 "未找到 Apple Development 证书，使用临时签名；重新编译后可能需要重新授权。"
  sign_args+=(--timestamp=none)
elif [[ "${HARDENED_RUNTIME:-0}" == "1" ]]; then
  sign_args+=(--options runtime)
else
  sign_args+=(--timestamp=none)
fi
codesign "${sign_args[@]}" "$app"
codesign --verify --strict --verbose=2 "$app"

print -r -- "$app"
