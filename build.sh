#!/bin/bash
# RailTrace 打包脚本
# 版本号唯一真相源是 Sources/RailTrace/Version.swift，本脚本自动读取并写入 Info.plist。
set -euo pipefail
cd "$(dirname "$0")"

VERSION="$(grep -E 'static let current = "' Sources/RailTrace/Version.swift | head -1 | sed -E 's/.*"([^"]+)".*/\1/')"
BUILD_NUM="$(grep -E 'static let build = "' Sources/RailTrace/Version.swift | head -1 | sed -E 's/.*"([^"]+)".*/\1/')"
if [ -z "$VERSION" ]; then
  echo "无法从 Version.swift 读取版本号"; exit 1
fi

echo "==> RailTrace ${VERSION} (build ${BUILD_NUM})"

if [ ! -f Resources/AppIcon.icns ]; then
  echo "==> 图标不存在，先生成"
  bash Resources/make-icon.sh
fi

for f in Resources/stations.json Resources/train_routes.json Resources/china_geo.json; do
  if [ ! -f "$f" ]; then
    echo "==> 缺少 $f，先跑 Scripts/ 下的数据脚本"; exit 1
  fi
done

echo "==> 编译"
# 第一个 --disable-sandbox 是 SwiftPM 的（编译 Package.swift 时用）；
# -Xswiftc 那个传给编译器，关掉宏插件服务的 seatbelt —— macOS 27 起 sandbox-exec 被禁，
# 不传会导致 @State/@Observable/#Preview 等宏报 "produced malformed response"。
swift build -c release --disable-sandbox -Xswiftc -disable-sandbox

APP="dist/RailTrace.app"
echo "==> 组装 ${APP}"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp .build/release/RailTrace "$APP/Contents/MacOS/RailTrace"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
cp Resources/stations.json "$APP/Contents/Resources/stations.json"
cp Resources/train_routes.json "$APP/Contents/Resources/train_routes.json"
cp Resources/china_geo.json "$APP/Contents/Resources/china_geo.json"
cp Resources/Info.plist "$APP/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString ${VERSION}" "$APP/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleVersion ${BUILD_NUM}" "$APP/Contents/Info.plist"
printf 'APPL????' > "$APP/Contents/PkgInfo"

echo "==> 清理扩展属性"
xattr -cr "$APP"

clean_xattrs() {
  xattr -d com.apple.FinderInfo "$APP" 2>/dev/null || true
  xattr -d "com.apple.fileprovider.fpfs#P" "$APP" 2>/dev/null || true
}

echo "==> ad-hoc 签名"
signed=0
attempt=1
while [ "$attempt" -le 3 ]; do
  clean_xattrs
  if codesign --force --sign - --identifier com.railtrace.app --strip-disallowed-xattrs "$APP" 2>/tmp/railtrace-sign.err; then
    clean_xattrs
    if codesign --verify --deep --strict "$APP" 2>/tmp/railtrace-verify.err; then
      signed=1
      break
    fi
  fi
  echo "     第 ${attempt} 次未通过，清理后重试"
  attempt=$((attempt + 1))
  sleep 0.4
done

if [ "$signed" -ne 1 ]; then
  echo "签名失败："
  cat /tmp/railtrace-sign.err 2>/dev/null || true
  cat /tmp/railtrace-verify.err 2>/dev/null || true
  exit 1
fi
echo "==> 签名校验通过"

echo "==> 打包 DMG"
bash make-dmg.sh "${VERSION}"

echo ""
echo "构建完成"
echo "  app: dist/RailTrace.app"
echo "  dmg: dist/RailTrace-${VERSION}.dmg"
