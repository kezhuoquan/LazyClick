#!/bin/zsh
# LazyClick 版本号。唯一来源是仓库根目录的 VERSION。
#
#   ./Scripts/version.sh                 打印 1.0.0
#   ./Scripts/version.sh check           核对 Info.plist、AppVersion 和网页
#   ./Scripts/version.sh sync            把 VERSION 写回这些位置
#   ./Scripts/version.sh set 1.2.3       修改并同步
#   ./Scripts/version.sh bump patch      major、minor 或 patch
#   ./Scripts/version.sh notes           打印 CHANGELOG 中当前版本的说明
#
# 应用内显示「版本 1.0.0」。Git 标签和产品页使用 v1.0.0。
# 正式发布：提交 VERSION 后推送与之相同的标签，例如 v1.0.0。
set -euo pipefail

if [[ -n "${LAZYCLICK_ROOT:-}" ]]; then
  root="$(cd "$LAZYCLICK_ROOT" && pwd)"
else
  root="$(cd "$(dirname "$0")/.." && pwd)"
fi

version_file="$root/VERSION"
app_plist="$root/Resources/Info.plist"
mic_plist="$root/Mic/Info.plist"
swift_file="$root/LazyClick/Support/AppVersion.swift"
website="$root/Website/index.html"
changelog="$root/CHANGELOG.md"
semver_re='^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$'

usage() {
  print -u2 -- "用法: ./Scripts/version.sh [print|check|sync|notes|set X.Y.Z|bump major|minor|patch]"
  exit 1
}

require_semver() {
  local value="$1"
  if [[ ! "$value" =~ $semver_re ]]; then
    print -u2 -- "版本必须是 x.y.z，不能有前导零或 v 前缀：${value}"
    exit 1
  fi
}

read_version() {
  local value
  if [[ ! -f "$version_file" ]]; then
    print -u2 -- "缺少 $version_file"
    exit 1
  fi
  value="$(tr -d '[:space:]' < "$version_file")"
  require_semver "$value"
  print -r -- "$value"
}

plist_value() {
  /usr/libexec/PlistBuddy -c "Print :$2" "$1" | tr -d '[:space:]'
}

write_plists() {
  local version="$1"
  python3 - "$version" "$app_plist" "$mic_plist" <<'PY'
import pathlib, re, sys
version, *paths = sys.argv[1:]
keys = ("CFBundleShortVersionString", "CFBundleVersion")
for raw in paths:
    file = pathlib.Path(raw)
    text = file.read_text()
    for key in keys:
        text, count = re.subn(
            rf"(<key>{key}</key>\s*<string>)[^<]*(</string>)",
            rf"\g<1>{version}\2",
            text,
            count=1,
        )
        if count != 1:
            raise SystemExit(f"{raw} 缺少 {key}")
    file.write_text(text)
PY
}

write_swift() {
  local version="$1" tmp
  tmp="$(mktemp)"
  cat > "$tmp" <<EOF
/// Marketing version. \`Scripts/version.sh\` rewrites this file from \`VERSION\`.
enum AppVersion {
    static let marketing = "${version}"
}
EOF
  if [[ -f "$swift_file" ]] && cmp -s "$tmp" "$swift_file"; then
    rm "$tmp"
  else
    mkdir -p "${swift_file:h}"
    mv "$tmp" "$swift_file"
  fi
}

write_website() {
  local version="$1"
  python3 - "$version" "$website" <<'PY'
import pathlib, re, sys
version, raw = sys.argv[1:]
file = pathlib.Path(raw)
text = file.read_text()
updated, count = re.subn(
    r"<!--app-version-->v?[0-9]+\.[0-9]+\.[0-9]+<!--/app-version-->",
    f"<!--app-version-->v{version}<!--/app-version-->",
    text,
)
if count < 1:
    raise SystemExit(f"{raw} 没有 <!--app-version--> 标记")
if updated != text:
    file.write_text(updated)
PY
}

sync_version() {
  local version="$1"
  write_plists "$version"
  write_swift "$version"
  write_website "$version"
}

remind_changelog() {
  print -u2 -- "已设为 $1。请在 CHANGELOG.md 写上这一版的说明。"
}

check_version() {
  local version actual failed=0 markers
  version="$(read_version)"
  for plist in "$app_plist" "$mic_plist"; do
    for key in CFBundleShortVersionString CFBundleVersion; do
      actual="$(plist_value "$plist" "$key")"
      if [[ "$actual" != "$version" ]]; then
        print -u2 -- "${plist#"$root"/} 的 ${key} 是 ${actual}，应为 ${version}"
        failed=1
      fi
    done
  done
  if [[ ! -f "$swift_file" ]]; then
    print -u2 -- "缺少 ${swift_file#"$root"/}"
    failed=1
  else
    actual="$(sed -n 's/.*static let marketing = "\([^"]*\)".*/\1/p' "$swift_file" | head -n 1)"
    if [[ "$actual" != "$version" ]]; then
      print -u2 -- "AppVersion.marketing 是 ${actual:-空}，应为 ${version}"
      failed=1
    fi
  fi
  markers="$(python3 - "$website" <<'PY'
import pathlib, re, sys
text = pathlib.Path(sys.argv[1]).read_text()
found = re.findall(r"<!--app-version-->v?([0-9]+\.[0-9]+\.[0-9]+)<!--/app-version-->", text)
print("\n".join(found))
PY
)"
  if [[ -z "$markers" ]]; then
    print -u2 -- "网页没有版本标记"
    failed=1
  else
    while IFS= read -r actual; do
      if [[ "$actual" != "$version" ]]; then
        print -u2 -- "网页版本是 ${actual}，应为 ${version}"
        failed=1
      fi
    done <<< "$markers"
  fi
  if [[ "$failed" -ne 0 ]]; then
    exit 1
  fi
  print -r -- "版本一致：${version}"
}

notes_for() {
  local version="$1"
  if [[ ! -f "$changelog" ]]; then
    print -u2 -- "缺少 CHANGELOG.md"
    exit 1
  fi
  python3 - "$version" "$changelog" <<'PY'
import pathlib, re, sys
version, raw = sys.argv[1:]
text = pathlib.Path(raw).read_text()
match = re.search(
    rf"^## \[{re.escape(version)}\][^\n]*\n(.*?)(?=^## \[|\Z)",
    text,
    re.M | re.S,
)
if not match or not match.group(1).strip():
    raise SystemExit(f"CHANGELOG.md 没有 [{version}] 的说明")
print(match.group(1).strip())
PY
}

bump_version() {
  local part="$1" version major minor patch rest
  version="$(read_version)"
  major="${version%%.*}"
  rest="${version#*.}"
  minor="${rest%%.*}"
  patch="${rest#*.}"
  case "$part" in
    major) major=$((major + 1)); minor=0; patch=0 ;;
    minor) minor=$((minor + 1)); patch=0 ;;
    patch) patch=$((patch + 1)) ;;
    *)
      print -u2 -- "递增只能是 major、minor 或 patch"
      exit 1
      ;;
  esac
  print -r -- "${major}.${minor}.${patch}"
}

if [[ $# -eq 0 ]]; then
  read_version
  exit 0
fi

case "$1" in
  print)
    [[ $# -eq 1 ]] || usage
    read_version
    ;;
  check)
    [[ $# -eq 1 ]] || usage
    check_version
    ;;
  sync)
    [[ $# -eq 1 ]] || usage
    sync_version "$(read_version)"
    ;;
  notes)
    [[ $# -eq 1 ]] || usage
    notes_for "$(read_version)"
    ;;
  set)
    [[ $# -eq 2 ]] || usage
    require_semver "$2"
    previous="$(read_version)"
    if [[ "$previous" != "$2" ]]; then
      printf '%s\n' "$2" > "$version_file"
      remind_changelog "$2"
    fi
    sync_version "$2"
    print -r -- "$2"
    ;;
  bump)
    [[ $# -eq 2 ]] || usage
    next="$(bump_version "$2")"
    printf '%s\n' "$next" > "$version_file"
    sync_version "$next"
    remind_changelog "$next"
    print -r -- "$next"
    ;;
  *)
    usage
    ;;
esac
