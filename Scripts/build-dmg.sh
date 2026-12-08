#!/bin/bash
# build/Dachsniff.app을 설치용 DMG(build/Dachsniff-<버전>.dmg)로 묶는다. 창에는 배경 그림, 앱, Applications 바로가기가 있다.
# 사용: bash Scripts/build-dmg.sh [--notarize]
#
# - 창 배치(.DS_Store)는 dmgbuild가 직접 쓴다. Finder를 AppleScript로 움직이지 않아 자동화 권한을 묻지 않는다.
#   uv가 있어야 한다(brew install uv). dmgbuild는 아래 버전으로 고정해 받아 쓴다.
# - 배경을 바꾸려면 Scripts/generate-dmg-background.swift를 고쳐 다시 돌리고 Resources/dmg/background.tiff를 커밋한다.
# - --notarize: Developer ID로 DMG에 서명하고 공증을 받아 붙인다. 앱은 build-app.sh --notarize로 먼저 공증해 두어야 한다.
#   인증서·공증 프로필은 build-app.sh와 같다(SIGN_IDENTITY, NOTARY_PROFILE).
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP="$ROOT/build/Dachsniff.app"
DMGBUILD_VERSION="2.0.0"
NOTARIZE=0
for arg in "$@"; do
    case "$arg" in
        --notarize) NOTARIZE=1 ;;
        *) echo "알 수 없는 인자: $arg" >&2; exit 2 ;;
    esac
done
[ -d "$APP" ] || { echo "$APP이 없습니다. 먼저 Scripts/build-app.sh를 실행하세요." >&2; exit 1; }
command -v uvx >/dev/null || { echo "uv가 필요합니다: brew install uv" >&2; exit 1; }

VERSION="$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$APP/Contents/Info.plist")"
DMG="$ROOT/build/Dachsniff-$VERSION.dmg"
rm -f "$DMG"
uvx --quiet "dmgbuild==$DMGBUILD_VERSION" -s "$ROOT/Scripts/dmg-settings.py" \
    -D app="$APP" -D root="$ROOT" "Dachsniff" "$DMG"

if [ "$NOTARIZE" = 1 ]; then
    NOTARY_PROFILE="${NOTARY_PROFILE:-dachsniff}"
    IDENTITY="${SIGN_IDENTITY:-}"
    if [ -z "$IDENTITY" ]; then
        IDS="$(security find-identity -v -p codesigning | sed -n 's/.*"\(Developer ID Application: .*\)"$/\1/p')"
        [ "$(grep -c . <<<"$IDS" || true)" = 1 ] || { echo "SIGN_IDENTITY로 Developer ID Application 인증서를 지정하세요." >&2; exit 1; }
        IDENTITY="$IDS"
    fi
    # 안의 앱이 공증된 것이어야 한다. 아니면 DMG를 공증해도 앱을 처음 열 때 막힌다.
    xcrun stapler validate "$APP" >/dev/null || { echo "앱이 공증되어 있지 않습니다. build-app.sh --notarize를 먼저." >&2; exit 1; }
    codesign --force --timestamp --sign "$IDENTITY" "$DMG"
    WORK="$(mktemp -d)"
    trap 'rm -rf "$WORK"' EXIT
    echo "DMG 공증 제출 중(프로필: $NOTARY_PROFILE)…"
    if ! xcrun notarytool submit "$DMG" --keychain-profile "$NOTARY_PROFILE" \
            --wait --output-format json >"$WORK/result.json"; then
        cat "$WORK/result.json" >&2 || true
        exit 1
    fi
    STATUS="$(plutil -extract status raw -o - "$WORK/result.json")"
    if [ "$STATUS" != "Accepted" ]; then
        SUBMISSION="$(plutil -extract id raw -o - "$WORK/result.json")"
        echo "DMG 공증 결과: $STATUS. 이유: xcrun notarytool log $SUBMISSION --keychain-profile $NOTARY_PROFILE" >&2
        exit 1
    fi
    xcrun stapler staple "$DMG"
    xcrun stapler validate "$DMG"
    # 브라우저로 받은 DMG를 열 때 Gatekeeper가 하는 검사. "source=Notarized Developer ID"여야 한다.
    spctl --assess --type open --context context:primary-signature --verbose=2 "$DMG"
fi

echo "DMG 완료: $DMG"
