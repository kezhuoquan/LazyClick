#!/bin/zsh
# Remove the virtual microphone and delete HCI file traces. Must run as root.
set -euo pipefail
launchctl bootout system/com.kxq.LazyClick.micfeed >/dev/null 2>&1 || true
rm -f /Library/LaunchDaemons/com.kxq.LazyClick.micfeed.plist
rm -rf "/Library/Application Support/LazyClick"
rm -rf /Library/Audio/Plug-Ins/HAL/LazyClickMic.driver
rm -f /var/log/lazyclick-mic.log
rm -f /tmp/lazyclick-hci.pklg /tmp/lazyclick-hci.err /tmp/lazyclick-hci.pid /tmp/lazyclick-hci-speak.pklg
killall coreaudiod >/dev/null 2>&1 || true
defaults delete /Library/Preferences/com.apple.MobileBluetooth.debug >/dev/null 2>&1 || true
if [[ -d /var/root/Library/Logs/Bluetooth ]]; then
  find /var/root/Library/Logs/Bluetooth -name '*.pklg' -delete
fi
if [[ -d /Library/Logs/Bluetooth ]]; then
  find /Library/Logs/Bluetooth -name '*.pklg' -delete
fi
killall bluetoothd >/dev/null 2>&1 || true
echo "removed"
