#!/bin/zsh
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$root/Mic"
sdk="$(xcrun --show-sdk-path)"
arch="${LAZYCLICK_ARCH:-arm64e}"
configuration="${CONFIGURATION:-release}"

compile() {
  clang -std=c11 -arch "$arch" -isysroot "$sdk" -mmacosx-version-min=14.0 "$@"
}

rm -rf build
mkdir -p build/LazyClickMic.driver/Contents/MacOS
cp Info.plist build/LazyClickMic.driver/Contents/Info.plist
compile -bundle -framework CoreAudio -framework CoreFoundation \
  -o build/LazyClickMic.driver/Contents/MacOS/LazyClickMic LazyClickMic.c
compile -framework CoreAudio -framework CoreFoundation \
  -o build/ContractTest ContractTest.c
compile -framework CoreAudio -framework CoreFoundation \
  -o build/MicProbe MicProbe.c
swift build --package-path "$root" --product LazyClickMicFeed -c "$configuration"
feed_bin="$(swift build --package-path "$root" -c "$configuration" --show-bin-path)"
cp "$feed_bin/LazyClickMicFeed" build/LazyClickMicFeed
codesign --force --sign - build/LazyClickMic.driver/Contents/MacOS/LazyClickMic
codesign --force --sign - build/LazyClickMicFeed
./build/ContractTest "$(pwd)/build/LazyClickMic.driver"
plutil -lint com.kxq.LazyClick.micfeed.plist
echo "built $arch and Swift feeder"
