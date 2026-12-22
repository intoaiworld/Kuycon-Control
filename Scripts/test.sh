#!/bin/bash
# 独立离线测试。没有导入硬件桥接头，也不链接 DDC.c。
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build/tests
xcrun swiftc -swift-version 5 -parse-as-library -target arm64-apple-macosx14.0 \
  Sources/{Display,Library,LoginItem,PanelModel,Schedule,Source,Video}.swift \
  Tests/SimLogin.swift Tests/SimVideo.swift Tests/OfflineTests.swift -o .build/tests/OfflineTests
.build/tests/OfflineTests
