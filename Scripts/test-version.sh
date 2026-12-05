#!/bin/bash
# Checks version sync and bump rules. Does not tag or publish.
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
version_sh="$root/Scripts/version.sh"
fail=0

ok() { echo "ok  $1"; }

bad() {
  echo "FAIL $1"
  fail=1
}

expect_eq() {
  local name="$1" actual="$2" expected="$3"
  if [[ "$actual" == "$expected" ]]; then
    ok "$name"
  else
    bad "$name expected '$expected', got '$actual'"
  fi
}

expect_status() {
  local name="$1" expected="$2"
  shift 2
  set +e
  "$@" >/tmp/lazyclick-version-test.out 2>/tmp/lazyclick-version-test.err
  local status=$?
  set -e
  if [[ "$status" -eq "$expected" ]]; then
    ok "$name"
  else
    bad "$name expected exit $expected, got $status"
    sed 's/^/    /' /tmp/lazyclick-version-test.err
  fi
}

printed="$(env -u LAZYCLICK_ROOT "$version_sh")"
if [[ "$printed" =~ ^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$ ]]; then
  ok "print"
else
  bad "print got '$printed'"
fi
expect_eq "print matches VERSION" "$printed" "$(tr -d '[:space:]' < "$root/VERSION")"

expect_status "check" 0 env -u LAZYCLICK_ROOT "$version_sh" check
notes="$(env -u LAZYCLICK_ROOT "$version_sh" notes)"
if [[ -n "$notes" && "$notes" != *"## ["* ]]; then
  ok "notes"
else
  bad "notes should be the current changelog body"
fi

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/Resources" "$tmp/Mic" "$tmp/LazyClick/Support" "$tmp/Website"
printf '1.0.0\n' > "$tmp/VERSION"
cat > "$tmp/Resources/Info.plist" <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
	<key>CFBundleShortVersionString</key>
	<string>1.0.0</string>
	<key>CFBundleVersion</key>
	<string>1.0.0</string>
</dict></plist>
EOF
cp "$tmp/Resources/Info.plist" "$tmp/Mic/Info.plist"
printf '%s\n' 'enum AppVersion { static let marketing = "1.0.0" }' > "$tmp/LazyClick/Support/AppVersion.swift"
printf '%s\n' '<span><!--app-version-->v1.0.0<!--/app-version--></span>' > "$tmp/Website/index.html"
cat > "$tmp/CHANGELOG.md" <<'EOF'
# 更新记录

## [0.9.0] - 2026-01-01

旧说明。

## [1.0.0] - 2026-11-29

首个版本。

## [9.9.9] - 2026-01-01

不应被读到。
EOF

run() { env LAZYCLICK_ROOT="$tmp" "$version_sh" "$@"; }

expect_status "fixture check" 0 run check
expect_eq "fixture notes" "$(run notes)" "首个版本。"

expect_status "reject short version" 1 run set 1.2
expect_status "reject v prefix" 1 run set v1.2.3
expect_status "reject leading zero" 1 run set 1.01.0
expect_eq "rejected set keeps version" "$(run print)" "1.0.0"

run set 1.9.9 >/dev/null
expect_eq "set" "$(run print)" "1.9.9"
expect_eq "set plist" "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$tmp/Resources/Info.plist")" "1.9.9"
expect_eq "set build" "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$tmp/Mic/Info.plist")" "1.9.9"
expect_eq "set website" "$(sed -n 's/.*<!--app-version-->v\([0-9.]*\)<!--\/app-version-->.*/\1/p' "$tmp/Website/index.html")" "1.9.9"
if grep -q 'static let marketing = "1.9.9"' "$tmp/LazyClick/Support/AppVersion.swift"; then
  ok "set swift"
else
  bad "set swift"
fi

run bump minor >/dev/null
expect_eq "bump minor" "$(run print)" "1.10.0"
run bump patch >/dev/null
expect_eq "bump patch" "$(run print)" "1.10.1"
run bump major >/dev/null
expect_eq "bump major" "$(run print)" "2.0.0"
expect_status "fixture check after bump" 0 run check

python3 - "$tmp/Resources/Info.plist" <<'PY'
import pathlib, sys
path = pathlib.Path(sys.argv[1])
path.write_text(path.read_text().replace(">2.0.0<", ">0.0.1<", 1))
PY
expect_status "drift fails" 1 run check
expect_status "sync repairs" 0 run sync
expect_status "repaired check" 0 run check

if [[ "$fail" -ne 0 ]]; then
  exit 1
fi
echo "version checks passed"
