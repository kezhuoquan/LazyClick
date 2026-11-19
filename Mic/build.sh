#!/bin/zsh
set -euo pipefail
cd "$(dirname "$0")"
sdk="$(xcrun --show-sdk-path)"
arch="${LAZYCLICK_ARCH:-arm64e}"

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
clang -std=c11 -arch arm64 -isysroot "$sdk" -mmacosx-version-min=14.0 \
  -o build/LazyClickMicFeed LazyClickMicFeed.c
codesign --force --sign - build/LazyClickMic.driver/Contents/MacOS/LazyClickMic
./build/ContractTest "$(pwd)/build/LazyClickMic.driver"
echo "built $arch"
