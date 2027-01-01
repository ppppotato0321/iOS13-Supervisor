#!/bin/bash
# 下载 Cowabunga Lite v2.1.2 官方发布包（GPL-3.0），把转载的 7 个二进制文件放进 vendor/CowabungaLite。
# 仓库里只保存文本（CreateBackup.sh / LICENSE / NOTICE.md）；二进制不入库，克隆后跑一次本脚本即可。
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$HERE/.." && pwd)"
VENDOR="$ROOT/vendor/CowabungaLite"
URL="https://github.com/leminlimez/CowabungaLite/releases/download/v2.1.2/MacOS_12_Cowabunga_Lite.zip"

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

echo "==> 下载 Cowabunga Lite v2.1.2 发布包"
curl -fsSL --retry 3 --max-time 300 -o "$TMP/cow.zip" "$URL"

echo "==> 解压并复制转载文件"
unzip -q "$TMP/cow.zip" -d "$TMP/ext"
APP_DIR="$(find "$TMP/ext" -maxdepth 1 -name '*.app' | head -n 1)"
if [ -z "$APP_DIR" ]; then
    echo "错误：发布包里没找到 .app" >&2
    exit 1
fi

mkdir -p "$VENDOR/Frameworks"
cp "$APP_DIR/Contents/Resources/CreateBackup.sh" "$VENDOR/CreateBackup.sh"
cp "$APP_DIR/Contents/Resources/idevicebackup2" "$VENDOR/idevicebackup2"
cp "$APP_DIR/Contents/Resources/ideviceinfo" "$VENDOR/ideviceinfo"
cp "$APP_DIR/Contents/Frameworks/"*.dylib "$VENDOR/Frameworks/"
chmod +x "$VENDOR/CreateBackup.sh" "$VENDOR/idevicebackup2" "$VENDOR/ideviceinfo"

echo "==> 校验 SHA-256"
cd "$ROOT"
shasum -a 256 -c - <<'EOF'
f45c2b41323dcd170e0ffde8015d725ed22b634be7346b40cf9154d92a91a58a  vendor/CowabungaLite/idevicebackup2
5786391d1d8681d7ba8ff3073aeaad319d82f1760a8fb63e284926536750cb50  vendor/CowabungaLite/ideviceinfo
6fcdf01b927fc132507a0c7f370602f05805dca13dcb66d70ba02455f5fa0753  vendor/CowabungaLite/CreateBackup.sh
4778f9afa48b624988d5ca3c7dc0375cbfde3e0f6156a8d12bc23f39334e33ef  vendor/CowabungaLite/Frameworks/libimobiledevice-1.0.6.dylib
eb1c46dbd660b3a36cb9778945aeb28071b3de4f7266fd1ac74d7bbc37daa232  vendor/CowabungaLite/Frameworks/libimobiledevice-glue-1.0.0.dylib
49efa8d3f429941193f20e7d40d3198b0f7ee9f00c3746066446c63ef10a10b7  vendor/CowabungaLite/Frameworks/libplist-2.0.3.dylib
4c06d2a12da72540f1b0e8c4a56230d909d52907a2887e44a2740b48dc2fd175  vendor/CowabungaLite/Frameworks/libusbmuxd-2.0.6.dylib
EOF

echo "==> 完成：vendor/CowabungaLite 已就绪"
