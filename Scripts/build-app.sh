#!/bin/bash
# SwiftPM으로 빌드한 실행 파일을 FinderPlus.app 번들로 묶는다.
# 사용: bash Scripts/build-app.sh [release|debug] [--register]
#
# - Resources/Info.plist를 그대로 넣는다. 폴더 문서 형식(CFBundleDocumentTypes: public.folder, public.volume)이
#   들어 있어야 Dock 아이콘에 폴더 놓기·`open -a FinderPlus 폴더`·기본 파일 뷰어 등록이 된다. 빠졌으면 실패한다.
# - 서명: 기본은 임시(ad-hoc) 서명. 로그인 시 실행(SMAppService)과 기본 파일 뷰어 지정을 안정적으로 쓰려면
#   SIGN_IDENTITY="Developer ID Application: …"로 서명하고 /Applications에 두어야 한다(README "Finder 대신 쓰기").
# - --register: 만든 번들을 Launch Services에 다시 알린다(Info.plist를 바꾼 뒤 "다음으로 열기" 목록 등이 낡았을 때).
#   폴더 기본 앱을 바꾸지는 않는다.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
CONFIG="release"
REGISTER=0
for arg in "$@"; do
    case "$arg" in
        release|debug) CONFIG="$arg" ;;
        --register) REGISTER=1 ;;
        *) echo "알 수 없는 인자: $arg" >&2; exit 2 ;;
    esac
done
APP="$ROOT/build/FinderPlus.app"
PLIST="$ROOT/Resources/Info.plist"

# 7단계 기능에 필요한 항목이 Info.plist에 있는지 먼저 확인한다.
plutil -lint "$PLIST" >/dev/null
for key in CFBundleIdentifier CFBundleExecutable CFBundleDocumentTypes; do
    if ! /usr/libexec/PlistBuddy -c "Print :$key" "$PLIST" >/dev/null 2>&1; then
        echo "Info.plist에 $key가 없습니다." >&2
        exit 1
    fi
done
TYPES="$(/usr/libexec/PlistBuddy -c "Print :CFBundleDocumentTypes:0:LSItemContentTypes" "$PLIST")"
if ! grep -q "public.folder" <<<"$TYPES"; then
    echo "Info.plist의 문서 형식에 public.folder가 없습니다." >&2
    exit 1
fi

cd "$ROOT"
swift build -c "$CONFIG"
BIN="$(swift build -c "$CONFIG" --show-bin-path)/FinderPlus"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/FinderPlus"
cp "$PLIST" "$APP/Contents/Info.plist"
cp "$ROOT/Resources/Dachsniff.icns" "$APP/Contents/Resources/"
printf 'APPL????' > "$APP/Contents/PkgInfo"

IDENTITY="${SIGN_IDENTITY:--}"
if [ "$IDENTITY" = "-" ]; then
    # 임시(ad-hoc) 서명. 빌드할 때마다 서명이 바뀌어 폴더 접근 권한·전체 디스크 접근 권한을 다시 물을 수 있다.
    codesign --force --sign - "$APP"
else
    codesign --force --options runtime --timestamp --sign "$IDENTITY" "$APP"
fi
codesign --verify --strict "$APP"

if [ "$REGISTER" = 1 ]; then
    /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$APP"
fi

echo "빌드 완료: $APP (서명: $IDENTITY)"
