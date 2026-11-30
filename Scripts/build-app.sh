#!/bin/bash
# SwiftPM으로 빌드한 실행 파일을 FinderPlus.app 번들로 묶는다.
# 사용: bash Scripts/build-app.sh [release|debug]
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
CONFIG="${1:-release}"
APP="$ROOT/build/FinderPlus.app"

cd "$ROOT"
swift build -c "$CONFIG"
BIN="$(swift build -c "$CONFIG" --show-bin-path)/FinderPlus"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/FinderPlus"
cp "$ROOT/Resources/Info.plist" "$APP/Contents/Info.plist"

# 임시(ad-hoc) 서명. 빌드할 때마다 서명이 바뀌어 폴더 접근 권한을 다시 물을 수 있다.
codesign --force --sign - "$APP"

echo "빌드 완료: $APP"
