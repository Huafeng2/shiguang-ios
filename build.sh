#!/usr/bin/env bash
# 本地一键构建未签名 ipa（需要 macOS + Xcode + XcodeGen）：
#   ./build.sh   →  产物在 dist/Shiguang.ipa
set -euo pipefail
cd "$(dirname "$0")"

if ! command -v xcodegen >/dev/null 2>&1; then
  echo "缺少 xcodegen：先执行 brew install xcodegen"
  exit 1
fi
if ! xcode-select -p >/dev/null 2>&1; then
  echo "未找到 Xcode，请先安装 Xcode 并执行 sudo xcodebuild -license accept"
  exit 1
fi

if ! python3 -c "import PIL" >/dev/null 2>&1; then
  python3 -m pip install --quiet pillow
fi
python3 tools/make_icons.py
xcodegen generate

rm -rf build dist Payload
xcodebuild -project Shiguang.xcodeproj -scheme Shiguang -configuration Release \
  -sdk iphoneos -destination 'generic/platform=iOS' -derivedDataPath build \
  CODE_SIGNING_ALLOWED=NO CODE_SIGN_IDENTITY="" CODE_SIGNING_REQUIRED=NO build

mkdir -p dist Payload
cp -R build/Build/Products/Release-iphoneos/Shiguang.app Payload/
VER=$(sed -n 's/^[[:space:]]*MARKETING_VERSION: "\(.*\)"/\1/p' project.yml | head -1)
BUILD=$(sed -n 's/^[[:space:]]*CURRENT_PROJECT_VERSION: "\(.*\)"/\1/p' project.yml | head -1)
DATE=$(TZ=Asia/Shanghai date +%Y%m%d-%H%M%S)
NAME="Shiguang-${VER}-b${BUILD}-${DATE}"
zip -qry "dist/${NAME}.ipa" Payload
rm -rf Payload
shasum -a 256 "dist/${NAME}.ipa" | tee "dist/${NAME}.ipa.sha256"
ls -lh "dist/${NAME}.ipa"
echo "完成：dist/${NAME}.ipa（未签名，用爱思助手 / Sideloadly 自签安装）"
