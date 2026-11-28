#!/bin/zsh
# Turn off bluetoothd HCI file traces and delete captures. Administrator password required.
set -euo pipefail
echo "需要管理员密码。蓝牙会短暂断开。" >&2
sudo defaults delete /Library/Preferences/com.apple.MobileBluetooth.debug >/dev/null 2>&1 || true
sudo rm -f /var/log/lazyclick-mic.log /tmp/lazyclick-hci.pklg /tmp/lazyclick-hci.err /tmp/lazyclick-hci.pid /tmp/lazyclick-hci-speak.pklg
if [[ -d /var/root/Library/Logs/Bluetooth ]]; then
  sudo find /var/root/Library/Logs/Bluetooth -name '*.pklg' -delete
fi
if [[ -d /Library/Logs/Bluetooth ]]; then
  sudo find /Library/Logs/Bluetooth -name '*.pklg' -delete
fi
sudo killall bluetoothd >/dev/null 2>&1 || true
echo "disabled"
