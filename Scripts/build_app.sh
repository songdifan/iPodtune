#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_NAME="iPodTune"
BUILD_DIR="$ROOT_DIR/build"
APP_BUNDLE="$BUILD_DIR/$APP_NAME.app"

echo "▶ 正在构建 $APP_NAME (Release)..."
cd "$ROOT_DIR"
swift build -c release

BIN_PATH="$ROOT_DIR/.build/release/$APP_NAME"
if [[ ! -f "$BIN_PATH" ]]; then
  echo "✖ 未找到编译产物: $BIN_PATH"
  exit 1
fi

echo "▶ 正在组装 macOS 应用包: $APP_BUNDLE"
rm -rf "$APP_BUNDLE"
mkdir -p "$APP_BUNDLE/Contents/MacOS"
mkdir -p "$APP_BUNDLE/Contents/Resources"

cp "$BIN_PATH" "$APP_BUNDLE/Contents/MacOS/$APP_NAME"
chmod +x "$APP_BUNDLE/Contents/MacOS/$APP_NAME"

if [[ -f "$ROOT_DIR/Resources/AppIcon.icns" ]]; then
  cp "$ROOT_DIR/Resources/AppIcon.icns" "$APP_BUNDLE/Contents/Resources/AppIcon.icns"
fi

if [[ ! -x "$ROOT_DIR/Resources/bin/ipodtune-gpod" && -x "$ROOT_DIR/Scripts/build_gpod_helper.sh" ]]; then
  "$ROOT_DIR/Scripts/build_gpod_helper.sh"
fi

if [[ -x "$ROOT_DIR/Resources/bin/ipodtune-gpod" ]]; then
  mkdir -p "$APP_BUNDLE/Contents/Resources/bin"
  cp "$ROOT_DIR/Resources/bin/ipodtune-gpod" "$APP_BUNDLE/Contents/Resources/bin/ipodtune-gpod"
  chmod +x "$APP_BUNDLE/Contents/Resources/bin/ipodtune-gpod"
fi

cat > "$APP_BUNDLE/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>zh_CN</string>
    <key>CFBundleDisplayName</key>
    <string>iPodTune</string>
    <key>CFBundleExecutable</key>
    <string>iPodTune</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>com.antigravity.iPodTune</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>iPodTune</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>1.0.0</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSAppleEventsUsageDescription</key>
    <string>iPodTune 需要控制「音乐」App，以便将转换完成的歌曲一键导入您的音乐资料库。</string>
    <key>NSRemovableVolumesUsageDescription</key>
    <string>iPodTune 需要访问外置磁盘卷以识别您的 iPod、读取设备内歌曲封面并直接传输音乐。</string>
</dict>
</plist>
PLIST

# 本地 ad-hoc 签名，避免 macOS 首次启动拦截
codesign --force --deep --sign - "$APP_BUNDLE" >/dev/null 2>&1 || true

echo "✔ 已成功生成: $APP_BUNDLE"

# 若 /Applications/iPodTune.app 已存在且可写，自动同步更新，确保从程序坞或应用程序启动的是最新版
if [[ -d "/Applications/$APP_NAME.app" && -w "/Applications" ]]; then
  echo "▶ 正在同步更新 /Applications/$APP_NAME.app ..."
  rm -rf "/Applications/$APP_NAME.app"
  cp -R "$APP_BUNDLE" "/Applications/$APP_NAME.app"
  /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "/Applications/$APP_NAME.app" >/dev/null 2>&1 || true
  echo "✔ 已同步更新: /Applications/$APP_NAME.app"
fi
