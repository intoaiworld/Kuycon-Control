#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build/tests
xcrun swiftc -parse-as-library Sources/WindowPlacement.swift Tests/WindowPlacementTests.swift -o .build/tests/PlacementTests
.build/tests/PlacementTests
xcrun swiftc -swift-version 5 -parse-as-library -target arm64-apple-macosx14.0 \
  Sources/{ControlWindow,Controls,Display,Library,LoginItem,Panel,PanelModel,Schedule,Source,Video,NewPages,WindowPlacement}.swift \
  Tests/SimLogin.swift Tests/SimVideo.swift Tests/WindowTests.swift -o .build/tests/WindowTests
.build/tests/WindowTests
