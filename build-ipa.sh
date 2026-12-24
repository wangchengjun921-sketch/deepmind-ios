#!/bin/bash
# 在 Mac 上运行：产出未签名 IPA，交给 AltStore/SideStore 用免费 Apple ID 签名安装
set -e
cd "$(dirname "$0")"
xcodebuild -project DeepMind.xcodeproj -scheme DeepMind \
  -configuration Release -sdk iphoneos \
  -derivedDataPath build \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO \
  CODE_SIGN_IDENTITY="" build
rm -rf Payload DeepMind-unsigned.ipa
mkdir Payload
cp -R build/Build/Products/Release-iphoneos/DeepMind.app Payload/
zip -r DeepMind-unsigned.ipa Payload
echo "完成: DeepMind-unsigned.ipa"
