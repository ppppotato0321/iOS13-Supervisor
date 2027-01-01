#!/bin/bash
# 重新编译并组装 iOS13监管模式.app。需要 macOS 命令行工具（xcode-select --install）。
# 想同时产出 Intel + Apple Silicon 通用版：UNIVERSAL=1 bash build_app.sh
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
APP="$HERE/iOS13监管模式.app"
BUILD="$HERE/build"
SRC="$HERE/src"
ASSETS="$HERE/assets"

mkdir -p "$BUILD"

ARCH="$(uname -m)"
UNIVERSAL="${UNIVERSAL:-0}"
SDK="$(xcrun --show-sdk-path)"

SOURCES=(
    "$SRC/USBMux.swift"
    "$SRC/SSHController.swift"
    "$SRC/Supervisor.swift"
    "$SRC/Session.swift"
    "$SRC/DelayOTA.swift"
    "$SRC/CowabungaLite.swift"
    "$SRC/CLI.swift"
    "$SRC/MainController.swift"
    "$SRC/AppDelegate.swift"
    "$SRC/main.swift"
)

compile_arch() { # $1 = arch, $2 = 输出二进制路径
    local arch="$1" out="$2"
    swiftc -O -swift-version 5 -sdk "$SDK" -target "${arch}-apple-macos12.0" \
        -framework AppKit -framework Foundation -framework UniformTypeIdentifiers \
        -o "$out" "${SOURCES[@]}"
}

if [ "$UNIVERSAL" = "1" ]; then
    echo "==> 编译 Swift 源码（通用二进制：x86_64 + arm64）"
    compile_arch x86_64 "$BUILD/iOS13Supervisor-x86_64"
    compile_arch arm64 "$BUILD/iOS13Supervisor-arm64"
    lipo -create -output "$BUILD/iOS13Supervisor" \
        "$BUILD/iOS13Supervisor-x86_64" "$BUILD/iOS13Supervisor-arm64"
else
    echo "==> 编译 Swift 源码（${ARCH}）"
    compile_arch "$ARCH" "$BUILD/iOS13Supervisor"
fi

echo "==> 组装 .app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BUILD/iOS13Supervisor" "$APP/Contents/MacOS/iOS13Supervisor"
if [ -f "$ASSETS/AppIcon.icns" ]; then
    cp "$ASSETS/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"
else
    echo "     （未找到 assets/AppIcon.icns：跳过自定义图标，可先运行 scripts/make_icon.sh 生成）"
fi

# Cowabunga Lite（GPL-3.0）转载组件：免越狱监管用的 libimobiledevice 工具 + CreateBackup.sh
# 署名与来源见 vendor/CowabungaLite/NOTICE.md 与 app 内“署名与来源”按钮
# 仓库中只保存文本文件；二进制由 scripts/fetch_vendor.sh 从 Cowabunga Lite v2.1.2 官方发布包下载。
VENDOR="$HERE/vendor/CowabungaLite"
if [ ! -x "$VENDOR/idevicebackup2" ] || [ ! -x "$VENDOR/ideviceinfo" ]; then
    echo "==> vendor 缺少 Cowabunga Lite 二进制，正在运行 scripts/fetch_vendor.sh"
    bash "$HERE/scripts/fetch_vendor.sh"
fi
mkdir -p "$APP/Contents/Frameworks" "$APP/Contents/Resources/CowabungaLite"
cp "$VENDOR/idevicebackup2" "$VENDOR/ideviceinfo" "$APP/Contents/MacOS/"
cp "$VENDOR/Frameworks/"*.dylib "$APP/Contents/Frameworks/"
cp "$VENDOR/CreateBackup.sh" "$VENDOR/LICENSE" "$VENDOR/NOTICE.md" "$APP/Contents/Resources/CowabungaLite/"
chmod +x "$APP/Contents/MacOS/idevicebackup2" "$APP/Contents/MacOS/ideviceinfo" "$APP/Contents/Resources/CowabungaLite/CreateBackup.sh"

cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>CFBundleDevelopmentRegion</key>
	<string>zh_CN</string>
	<key>CFBundleExecutable</key>
	<string>iOS13Supervisor</string>
	<key>CFBundleIconFile</key>
	<string>AppIcon</string>
	<key>CFBundleIdentifier</key>
	<string>com.potato.ios13supervisor</string>
	<key>CFBundleInfoDictionaryVersion</key>
	<string>6.0</string>
	<key>CFBundleName</key>
	<string>iOS13监管模式</string>
	<key>CFBundleDisplayName</key>
	<string>iOS13监管模式</string>
	<key>CFBundlePackageType</key>
	<string>APPL</string>
	<key>CFBundleShortVersionString</key>
	<string>1.3.0</string>
	<key>CFBundleVersion</key>
	<string>4</string>
	<key>LSApplicationCategoryType</key>
	<string>public.app-category.utilities</string>
	<key>LSMinimumSystemVersion</key>
	<string>12.0</string>
	<key>NSHighResolutionCapable</key>
	<true/>
	<key>NSPrincipalClass</key>
	<string>NSApplication</string>
	<key>NSHumanReadableCopyright</key>
	<string>本地工具 · 仅用于自己的设备</string>
</dict>
</plist>
PLIST

xattr -cr "$APP" 2>/dev/null || true
# 嵌套组件先逐个 ad-hoc 签名，再签整个 app
for f in "$APP/Contents/Frameworks/"*.dylib "$APP/Contents/MacOS/idevicebackup2" "$APP/Contents/MacOS/ideviceinfo"; do
    codesign --force --sign - "$f" >/dev/null 2>&1 || true
done
codesign --force --sign - "$APP" >/dev/null 2>&1 || true

echo "==> 完成：$APP"
