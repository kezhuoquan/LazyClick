#!/bin/zsh
# Copy the current HCI capture to a private file. Must be able to read the root log.
set -euo pipefail
sleep 60
owner="${SUDO_UID:-$(id -u)}"
group="${SUDO_GID:-$(id -g)}"
dest_dir="$(mktemp -d "${TMPDIR:-/tmp}/lazyclick-hci.XXXXXX")"
chmod 700 "$dest_dir"
dest="$dest_dir/speak.pklg"
cp /var/root/Library/Logs/Bluetooth/bluetoothd-hci-latest.pklg "$dest"
chown "$owner:$group" "$dest_dir" "$dest"
chmod 600 "$dest"
ls -l "$dest"
