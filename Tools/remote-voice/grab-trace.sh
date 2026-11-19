#!/bin/zsh
set -euo pipefail
sleep 60
cp /var/root/Library/Logs/Bluetooth/bluetoothd-hci-latest.pklg /tmp/lazyclick-hci-speak.pklg
chmod 644 /tmp/lazyclick-hci-speak.pklg
ls -l /tmp/lazyclick-hci-speak.pklg
