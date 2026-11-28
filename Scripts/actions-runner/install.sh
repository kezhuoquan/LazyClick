#!/bin/zsh
# Install the LazyClick release runner on this Mac and refuse fork pull requests.
# Runs as the current user. macOS LaunchAgents start at login, not at boot.
set -euo pipefail

repo="kezhuoquan/LazyClick"
runner_version="2.338.2"
runner_sha256="25a065af409ffa317ab4d5a3b614dd15fc9c40f2172bc1b35a1b1258e919a388"
runner_name="lazyclick-mac-mini"
label="xcode-27"
root="$(cd "$(dirname "$0")/../.." && pwd)"
install_root="${HOME}/.lazyclick"
runner_dir="${install_root}/actions-runner"
hook_dir="${install_root}/runner-hooks"
hook_path="${hook_dir}/job-started.sh"
archive="actions-runner-osx-arm64-${runner_version}.tar.gz"
download_url="https://github.com/actions/runner/releases/download/v${runner_version}/${archive}"

if [[ "$(id -u)" -eq 0 ]]; then
  echo "不要用 root 安装。macOS 上的 svc.sh 需要当前登录用户。" >&2
  exit 1
fi
if [[ "$(uname -m)" != "arm64" ]]; then
  echo "这个运行器只支持 Apple Silicon。" >&2
  exit 1
fi
for tool in gh swift xcodebuild clang git curl shasum brew; do
  if ! command -v "$tool" >/dev/null 2>&1; then
    echo "缺少命令：$tool" >&2
    exit 1
  fi
done
if ! command -v gtar >/dev/null 2>&1; then
  echo "安装 GNU tar，供 GitHub Pages 打包使用"
  brew install gnu-tar || brew install --build-from-source gnu-tar
fi
if ! gh auth status >/dev/null 2>&1; then
  echo "gh 未登录，无法注册运行器。" >&2
  exit 1
fi

echo "更新运行器拒绝脚本"
mkdir -p "$hook_dir" "$runner_dir"
cp "$root/Scripts/actions-runner/job-started.sh" "$hook_path"
chmod 755 "$hook_path"

if [[ ! -x "$runner_dir/config.sh" ]]; then
  echo "下载 actions-runner ${runner_version}"
  tmp="${install_root}/${archive}.partial"
  curl -fsSL "$download_url" -o "$tmp"
  actual="$(shasum -a 256 "$tmp" | awk '{print $1}')"
  if [[ "$actual" != "$runner_sha256" ]]; then
    rm -f "$tmp"
    echo "运行器压缩包校验失败" >&2
    exit 1
  fi
  tar -xzf "$tmp" -C "$runner_dir"
  rm -f "$tmp"
fi

# The runner reads this when it starts. Keep variables it already recorded.
touch "$runner_dir/.env"
upsert_env() {
  local key="$1" value="$2" file="$runner_dir/.env"
  local tmp="${file}.tmp"
  awk -v key="$key" -v value="$value" '
    BEGIN { found = 0 }
    index($0, key "=") == 1 { print key "=" value; found = 1; next }
    { print }
    END { if (!found) print key "=" value }
  ' "$file" > "$tmp"
  mv "$tmp" "$file"
}
upsert_env ACTIONS_RUNNER_HOOK_JOB_STARTED "$hook_path"
upsert_env LANG "en_US.UTF-8"
upsert_env LC_ALL "en_US.UTF-8"

if [[ ! -f "$runner_dir/.runner" ]]; then
  echo "注册运行器 ${runner_name}（系统标签 self-hosted，以及 ${label}）"
  token="$(gh api -X POST "repos/${repo}/actions/runners/registration-token" --jq .token)"
  if [[ -z "$token" || "$token" == "null" ]]; then
    echo "没有拿到注册令牌" >&2
    exit 1
  fi
  (
    cd "$runner_dir"
    ./config.sh \
      --unattended \
      --url "https://github.com/${repo}" \
      --token "$token" \
      --name "$runner_name" \
      --labels "$label" \
      --replace \
      --work _work
  )
  unset token
fi

echo "要求所有外部贡献者的 fork workflow 先经维护者批准"
gh api -X PUT "repos/${repo}/actions/permissions/fork-pr-contributor-approval" \
  -f approval_policy=all_external_contributors >/dev/null

cd "$runner_dir"
service_name="actions.runner.${repo//\//-}.${runner_name}"
plist="${HOME}/Library/LaunchAgents/${service_name}.plist"
if [[ ! -f "$plist" ]]; then
  ./svc.sh install
fi

# UserName in a user agent makes `launchctl load` fail on current macOS.
/usr/libexec/PlistBuddy -c "Delete :UserName" "$plist" >/dev/null 2>&1 || true
/usr/libexec/PlistBuddy -c "Add :EnvironmentVariables dict" "$plist" >/dev/null 2>&1 || true
/usr/libexec/PlistBuddy -c "Delete :EnvironmentVariables:ACTIONS_RUNNER_HOOK_JOB_STARTED" "$plist" >/dev/null 2>&1 || true
/usr/libexec/PlistBuddy -c "Add :EnvironmentVariables:ACTIONS_RUNNER_HOOK_JOB_STARTED string ${hook_path}" "$plist"
/usr/libexec/PlistBuddy -c "Delete :EnvironmentVariables:LANG" "$plist" >/dev/null 2>&1 || true
/usr/libexec/PlistBuddy -c "Add :EnvironmentVariables:LANG string en_US.UTF-8" "$plist"
/usr/libexec/PlistBuddy -c "Delete :EnvironmentVariables:LC_ALL" "$plist" >/dev/null 2>&1 || true
/usr/libexec/PlistBuddy -c "Add :EnvironmentVariables:LC_ALL string en_US.UTF-8" "$plist"
/usr/libexec/PlistBuddy -c "Delete :EnvironmentVariables:PATH" "$plist" >/dev/null 2>&1 || true
/usr/libexec/PlistBuddy -c "Add :EnvironmentVariables:PATH string /opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin" "$plist"

if pgrep -x Runner.Worker >/dev/null 2>&1; then
  echo "运行器正在执行任务，拒绝脚本已更新；空闲后再重启服务。"
  exit 0
fi

domain="gui/$(id -u)"
launchctl bootout "$domain" "$plist" >/dev/null 2>&1 || true
if ! launchctl bootstrap "$domain" "$plist"; then
  echo "登录项没有加载。请在本机终端重新运行 ./Scripts/actions-runner/install.sh。" >&2
  exit 1
fi
launchctl enable "$domain/${service_name}"
launchctl kickstart -k "$domain/${service_name}"
if ! launchctl print "$domain/${service_name}" >/dev/null; then
  echo "运行器服务没有处于已加载状态。" >&2
  exit 1
fi
echo "运行器已启动：${runner_name}"
