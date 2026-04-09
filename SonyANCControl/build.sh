#!/bin/sh
set -e
swift build "$@"
codesign --force --sign - --entitlements entitlements.plist .build/debug/SonyANCControl
echo "Built and signed: .build/debug/SonyANCControl"
