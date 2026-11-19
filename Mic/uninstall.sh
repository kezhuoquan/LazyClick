#!/bin/zsh
# Remove the virtual microphone and stop HCI file traces. Must run as root.
set -euo pipefail
launchctl bootout system/com.kxq.LazyClick.micfeed >/dev/null 2>&1 || true
rm -f /Library/LaunchDaemons/com.kxq.LazyClick.micfeed.plist
rm -rf "/Library/Application Support/LazyClick"
rm -rf /Library/Audio/Plug-Ins/HAL/LazyClickMic.driver
killall coreaudiod >/dev/null 2>&1 || true
defaults delete /Library/Preferences/com.apple.MobileBluetooth.debug >/dev/null 2>&1 || true
killall bluetoothd >/dev/null 2>&1 || true
echo "removed"
