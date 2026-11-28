#!/bin/zsh
# Turn on bluetoothd's own HCI file trace. PacketLogger live capture is
# rejected on this macOS with "Bluetooth Profile Required"; file traces are not.
# This records Bluetooth traffic for the whole Mac. Run disable-traces.sh when finished.
set -euo pipefail
killall packetlogger >/dev/null 2>&1 || true
defaults write /Library/Preferences/com.apple.MobileBluetooth.debug HCITraces -dict \
  StackDebugEnabled -bool true \
  HCILiveTraces -bool true \
  HCIFileTraces -bool true \
  RawAudioTrace -bool true \
  HCISkipAuth -bool true \
  HIDTrace -bool true \
  enableHIDLogging -bool true
killall bluetoothd >/dev/null 2>&1 || true
sleep 3
echo "==== prefs ===="
defaults read /Library/Preferences/com.apple.MobileBluetooth.debug HCITraces
echo "==== log dir ===="
ls -la /var/root/Library/Logs/Bluetooth 2>/dev/null || echo "no /var/root/Library/Logs/Bluetooth"
ls -la /Library/Logs/Bluetooth 2>/dev/null || echo "no /Library/Logs/Bluetooth"
