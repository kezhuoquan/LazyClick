#!/bin/zsh
# Capture the A2854 microphone from bluetoothd's HCI file trace and write a WAV.
# Live PacketLogger is rejected on this macOS ("Bluetooth Profile Required").
# File traces are not. Bluetooth drops for a moment. Administrator password required.
set -euo pipefail

root="$(cd "$(dirname "$0")/../.." && pwd)"
packetlogger="/Applications/PacketLogger.app/Contents/Resources/packetlogger"
output="${1:-$root/remote-voice.wav}"
seconds="${2:-25}"
trace_domain="/Library/Preferences/com.apple.MobileBluetooth.debug"
bin_dir="$(swift build --package-path "$root" --show-bin-path)"
decoder="$bin_dir/RemoteVoiceDecode"
capture_dir="$(mktemp -d "${TMPDIR:-/tmp}/lazyclick-hci.XXXXXX")"
chmod 700 "$capture_dir"
capture="$capture_dir/hci.pklg"

if [[ ! -x "$packetlogger" ]]; then
  echo "缺少 $packetlogger" >&2
  exit 1
fi

swift build --package-path "$root" --product RemoteVoiceDecode

cleanup() {
  echo "正在关闭蓝牙调试记录并删除抓包…" >&2
  rm -rf "$capture_dir"
  sudo defaults delete "$trace_domain" >/dev/null 2>&1 || true
  if [[ -d /var/root/Library/Logs/Bluetooth ]]; then
    sudo find /var/root/Library/Logs/Bluetooth -name '*.pklg' -delete
  fi
  sudo killall bluetoothd >/dev/null 2>&1 || true
}
trap cleanup EXIT INT TERM

echo "需要管理员密码。蓝牙会短暂断开。" >&2
sudo defaults write "$trace_domain" HCITraces -dict \
  StackDebugEnabled -bool true \
  HCILiveTraces -bool true \
  HCIFileTraces -bool true \
  RawAudioTrace -bool true \
  HCISkipAuth -bool true \
  enableHIDLogging -bool true
sudo killall bluetoothd || true
sleep 3

echo "现在按住遥控器侧面的 Siri 键说话，大约 ${seconds} 秒。" >&2
sleep "$seconds"

sudo cp /var/root/Library/Logs/Bluetooth/bluetoothd-hci-latest.pklg "$capture"
sudo chown "$(id -u):$(id -g)" "$capture"
chmod 600 "$capture"
"$packetlogger" convert -i "$capture" -s -f nhdr | "$decoder" --output "$output"
