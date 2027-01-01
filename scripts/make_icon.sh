#!/bin/bash
# 用 scripts/make_icon.swift 画 1024 图标并生成 assets/AppIcon.icns。
# 仅在仓库没有 assets/AppIcon.icns（二进制不入库）时使用，本地已有图标时不会被自动调用。
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$HERE/.." && pwd)"
BUILD="$ROOT/build"
ICONSET="$BUILD/AppIcon.iconset"

mkdir -p "$BUILD" "$ROOT/assets"
rm -rf "$ICONSET"
mkdir -p "$ICONSET"

echo "==> 编译并运行图标生成器"
swiftc -O -o "$BUILD/make_icon" "$HERE/make_icon.swift" -framework AppKit
"$BUILD/make_icon" "$BUILD/icon_1024.png"

echo "==> 生成 iconset"
sips -z 16 16 "$BUILD/icon_1024.png" --out "$ICONSET/icon_16x16.png" >/dev/null
sips -z 32 32 "$BUILD/icon_1024.png" --out "$ICONSET/icon_16x16@2x.png" >/dev/null
sips -z 32 32 "$BUILD/icon_1024.png" --out "$ICONSET/icon_32x32.png" >/dev/null
sips -z 64 64 "$BUILD/icon_1024.png" --out "$ICONSET/icon_32x32@2x.png" >/dev/null
sips -z 128 128 "$BUILD/icon_1024.png" --out "$ICONSET/icon_128x128.png" >/dev/null
sips -z 256 256 "$BUILD/icon_1024.png" --out "$ICONSET/icon_128x128@2x.png" >/dev/null
sips -z 256 256 "$BUILD/icon_1024.png" --out "$ICONSET/icon_256x256.png" >/dev/null
sips -z 512 512 "$BUILD/icon_1024.png" --out "$ICONSET/icon_256x256@2x.png" >/dev/null
sips -z 512 512 "$BUILD/icon_1024.png" --out "$ICONSET/icon_512x512.png" >/dev/null
cp "$BUILD/icon_1024.png" "$ICONSET/icon_512x512@2x.png"

echo "==> 打包 icns"
iconutil -c icns "$ICONSET" -o "$ROOT/assets/AppIcon.icns"
echo "==> 完成：assets/AppIcon.icns"
