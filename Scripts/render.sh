#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build/tests
xcrun swiftc -swift-version 5 -parse-as-library -target arm64-apple-macosx14.0 \
  Sources/{Controls,Display,Library,LoginItem,Panel,PanelModel,Schedule,Source,Video,NewPages}.swift Tests/SimLogin.swift Tests/SimVideo.swift Tests/Render.swift -o .build/tests/Render
.build/tests/Render
