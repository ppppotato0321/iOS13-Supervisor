#!/bin/bash
# 编译并运行离线自测（不修改设备，只读取 usbmux 设备列表）。
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$HERE/.." && pwd)"
SRC="$ROOT/src"
BUILD="$ROOT/build"
mkdir -p "$BUILD"

ARCH="$(uname -m)"
TARGET="${ARCH}-apple-macos12.0"
SDK="$(xcrun --show-sdk-path)"

echo "==> 编译测试二进制"
swiftc -O -swift-version 5 -sdk "$SDK" -target "$TARGET" \
    -o "$BUILD/iOS13SupervisorTests" \
    "$SRC/USBMux.swift" \
    "$SRC/SSHController.swift" \
    "$SRC/Supervisor.swift" \
    "$SRC/Session.swift" \
    "$SRC/DelayOTA.swift" \
    "$SRC/CowabungaLite.swift" \
    "$HERE/main.swift"

# 组装测试用 Cowabunga Lite 运行时目录（模拟 .app 的 Contents/MacOS + Contents/Frameworks + Contents/Resources 布局）
RUNTIME="$BUILD/test_runtime"
VENDOR="$ROOT/vendor/CowabungaLite"
rm -rf "$RUNTIME"
mkdir -p "$RUNTIME/MacOS" "$RUNTIME/Frameworks" "$RUNTIME/Resources/CowabungaLite"
cp "$VENDOR/idevicebackup2" "$VENDOR/ideviceinfo" "$RUNTIME/MacOS/"
cp "$VENDOR/Frameworks/"*.dylib "$RUNTIME/Frameworks/"
cp "$VENDOR/CreateBackup.sh" "$VENDOR/NOTICE.md" "$VENDOR/LICENSE" "$RUNTIME/Resources/CowabungaLite/"
chmod +x "$RUNTIME/MacOS/idevicebackup2" "$RUNTIME/MacOS/ideviceinfo" "$RUNTIME/Resources/CowabungaLite/CreateBackup.sh"

I13SUP_FIXTURES="$HERE/fixtures" \
I13SUP_COWABUNGA_BIN="$RUNTIME/MacOS" \
I13SUP_COWABUNGA_DIR="$RUNTIME/Resources/CowabungaLite" \
exec "$BUILD/iOS13SupervisorTests"
