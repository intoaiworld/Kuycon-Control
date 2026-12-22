#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
if [ ! -d "Kuycon Control.xcodeproj" ]; then xcodegen generate; fi
xcodebuild -project "Kuycon Control.xcodeproj" -scheme "Kuycon Control" \
  -configuration Release -derivedDataPath "$PWD/.build/DD" \
  -destination 'platform=macOS,arch=arm64' -quiet build
codesign --verify --strict --verbose=2 ".build/DD/Build/Products/Release/Kuycon Control.app"
