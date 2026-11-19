#!/bin/zsh
# Install the HAL plug-in and roll it back if coreaudiod stays busy.
# Audio drops for a moment. Must run as root.
set -euo pipefail
source_driver="$(cd "$(dirname "$0")" && pwd)/build/LazyClickMic.driver"
dest="/Library/Audio/Plug-Ins/HAL/LazyClickMic.driver"
if [[ ! -d "$source_driver" ]]; then
  echo "先运行 Mic/build.sh" >&2
  exit 1
fi
mkdir -p /Library/Audio/Plug-Ins/HAL
rm -rf "$dest"
cp -R "$source_driver" "$dest"
codesign --force --sign - "$dest/Contents/MacOS/LazyClickMic" || true
killall coreaudiod >/dev/null 2>&1 || true
sleep 2

busy=0
for _ in {1..16}; do
  pid="$(pgrep -x coreaudiod | head -1 || true)"
  cpu=0
  if [[ -n "$pid" ]]; then
    cpu="$(ps -p "$pid" -o %cpu= | awk '{printf "%d", $1}')"
  fi
  echo "coreaudiod cpu=${cpu}"
  if [[ "$cpu" -ge 80 ]]; then
    busy=$((busy + 1))
  else
    busy=0
  fi
  if [[ "$busy" -ge 4 ]]; then
    echo "coreaudiod 持续忙碌，正在卸掉 LazyClick Mic" >&2
    rm -rf "$dest"
    killall coreaudiod >/dev/null 2>&1 || true
    exit 2
  fi
  sleep 1
done
echo "plugin installed"
