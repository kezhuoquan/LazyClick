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
capture="/tmp/lazyclick-hci.pklg"

if [[ ! -x "$packetlogger" ]]; then
  echo "缺少 $packetlogger" >&2
  exit 1
fi

swift build --package-path "$root" --product RemoteVoiceDecode

cleanup() {
  echo "正在关闭蓝牙调试记录…" >&2
  sudo defaults delete "$trace_domain" >/dev/null 2>&1 || true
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
sudo chmod 644 "$capture"
"$packetlogger" convert -i "$capture" -s -f nhdr | "$decoder" --output "$output"
