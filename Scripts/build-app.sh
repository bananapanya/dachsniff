#!/bin/bash
# SwiftPM으로 빌드한 실행 파일을 Dachsniff.app 번들로 묶는다.
# 사용: bash Scripts/build-app.sh [release|debug] [--register] [--notarize]
#
# - Resources/Info.plist를 그대로 넣는다. 폴더 문서 형식(CFBundleDocumentTypes: public.folder, public.volume)이
#   들어 있어야 Dock 아이콘에 폴더 놓기·`open -a Dachsniff 폴더`·기본 파일 뷰어 등록이 된다. 빠졌으면 실패한다.
# - 서명: 키체인에 "Developer ID Application" 인증서가 하나면 그것으로 서명한다. 서명이 그대로라 다시 빌드해도
#   macOS가 폴더 접근 권한을 다시 묻지 않는다. 없으면 임시(ad-hoc) 서명. SIGN_IDENTITY로 정할 수 있다("-"는 임시 서명).
# - --register: 만든 번들을 Launch Services에 다시 알린다(Info.plist를 바꾼 뒤 "다음으로 열기" 목록 등이 낡았을 때).
#   폴더 기본 앱을 바꾸지는 않는다.
# - --notarize: 배포용 빌드. Developer ID로 서명(hardened runtime)하고 Apple 공증을 받아 번들에 붙인 뒤(staple)
#   Gatekeeper 검사를 하고 build/Dachsniff-<버전>.zip과 자동 업데이트용 build/latest.json을 만든다. release에서만 된다.
#   "Developer ID Application" 인증서가 없거나 여러 개인데 SIGN_IDENTITY도 없으면 실패한다.
#   릴리스까지 하려면 Scripts/release.sh를 쓴다.
#   공증 자격 증명은 키체인 프로필로 미리 한 번 저장해 둔다(NOTARY_PROFILE, 기본 "dachsniff"):
#     xcrun notarytool store-credentials dachsniff --apple-id <Apple ID> --team-id <팀 ID> --password <앱 암호>
#   앱 암호는 account.apple.com > 로그인 및 보안 > 앱 암호에서 만든다.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
CONFIG="release"
REGISTER=0
NOTARIZE=0
for arg in "$@"; do
    case "$arg" in
        release|debug) CONFIG="$arg" ;;
        --register) REGISTER=1 ;;
        --notarize) NOTARIZE=1 ;;
        *) echo "알 수 없는 인자: $arg" >&2; exit 2 ;;
    esac
done
APP="$ROOT/build/Dachsniff.app"
PLIST="$ROOT/Resources/Info.plist"
NOTARY_PROFILE="${NOTARY_PROFILE:-dachsniff}"

# 빌드 전에 인증서부터 고른다(빌드가 끝난 뒤에 실패하지 않게).
IDENTITY="${SIGN_IDENTITY:-}"
if [ -z "$IDENTITY" ]; then
    IDS="$(security find-identity -v -p codesigning | sed -n 's/.*"\(Developer ID Application: .*\)"$/\1/p')"
    COUNT="$(grep -c . <<<"$IDS" || true)"
    if [ "$COUNT" = 1 ]; then
        IDENTITY="$IDS"
    elif [ "$NOTARIZE" = 1 ]; then
        echo "키체인의 Developer ID Application 인증서가 $COUNT개입니다. SIGN_IDENTITY로 하나를 지정하세요." >&2
        [ -n "$IDS" ] && echo "$IDS" >&2
        exit 1
    else
        IDENTITY="-"
    fi
fi
if [ "$NOTARIZE" = 1 ]; then
    if [ "$CONFIG" != "release" ]; then
        echo "--notarize는 release 빌드에서만 쓸 수 있습니다." >&2
        exit 2
    fi
    case "$IDENTITY" in
        "Developer ID Application:"*) ;;
        *) echo "공증에는 Developer ID Application 인증서가 필요합니다: $IDENTITY" >&2; exit 1 ;;
    esac
fi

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

# 번들 ID가 코드의 것과 다르면 설정 옮기기와 자동 업데이트가 동작하지 않는다.
IDENTITY_SWIFT="$ROOT/Sources/DachsniffCore/AppIdentity.swift"
BUNDLE_ID="$(sed -n 's/.* bundleID = "\(.*\)"/\1/p' "$IDENTITY_SWIFT")"
TEAM_ID="$(sed -n 's/.* teamID = "\(.*\)"/\1/p' "$IDENTITY_SWIFT")"
if [ "$(/usr/libexec/PlistBuddy -c "Print :CFBundleIdentifier" "$PLIST")" != "$BUNDLE_ID" ]; then
    echo "Info.plist의 번들 ID가 AppIdentity.swift($BUNDLE_ID)와 다릅니다." >&2
    exit 1
fi

cd "$ROOT"
swift build -c "$CONFIG"
BIN="$(swift build -c "$CONFIG" --show-bin-path)/Dachsniff"

# 실행 파일에 적힌 SDK 버전이 실제 SDK와 다르면 macOS가 옛 앱으로 보고 호환 동작으로 돌린다(Package.swift의 sdkLinkerSettings).
SDK_VERSION="$(xcrun --sdk macosx --show-sdk-version)"
BUILT_SDK="$(vtool -show-build "$BIN" | awk '$1 == "sdk" { sdk = $2 } END { print sdk }')"
if [ "$BUILT_SDK" != "$SDK_VERSION" ]; then
    echo "실행 파일의 SDK 버전이 $BUILT_SDK입니다. $SDK_VERSION이어야 합니다." >&2
    exit 1
fi

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/Dachsniff"
cp "$PLIST" "$APP/Contents/Info.plist"
cp "$ROOT/Resources/Dachsniff.icns" "$APP/Contents/Resources/"
printf 'APPL????' > "$APP/Contents/PkgInfo"

if [ "$IDENTITY" = "-" ]; then
    # 빌드할 때마다 서명이 바뀌어 폴더 접근 권한·전체 디스크 접근 권한을 다시 물을 수 있다.
    codesign --force --sign - "$APP"
elif [ "$NOTARIZE" = 1 ]; then
    codesign --force --options runtime --timestamp --sign "$IDENTITY" "$APP"
    # 설치된 앱의 자동 업데이트가 받아들이는 조건(UpdateSignature)이다. 어긋나면 아무도 업데이트하지 못한다.
    codesign --verify --strict -R="anchor apple generic and identifier \"$BUNDLE_ID\" and certificate leaf[subject.OU] = \"$TEAM_ID\"" "$APP"
else
    # 개발용은 Apple 시간 서버를 기다리지 않는다.
    codesign --force --options runtime --timestamp=none --sign "$IDENTITY" "$APP"
fi
codesign --verify --strict "$APP"

if [ "$REGISTER" = 1 ]; then
    /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$APP"
fi

if [ "$NOTARIZE" = 1 ]; then
    VERSION="$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$PLIST")"
    WORK="$(mktemp -d)"
    trap 'rm -rf "$WORK"' EXIT
    # 공증은 zip으로 올린다. 결과(티켓)는 zip이 아니라 번들에 붙인다.
    ditto -c -k --keepParent "$APP" "$WORK/upload.zip"
    echo "공증 제출 중(프로필: $NOTARY_PROFILE). 보통 몇 분 걸린다…"
    if ! xcrun notarytool submit "$WORK/upload.zip" --keychain-profile "$NOTARY_PROFILE" \
            --wait --output-format json >"$WORK/result.json"; then
        cat "$WORK/result.json" >&2 || true
        echo "공증 제출에 실패했습니다. 키체인 프로필이 없으면 먼저 저장하세요:" >&2
        echo "  xcrun notarytool store-credentials $NOTARY_PROFILE --apple-id <Apple ID> --team-id <팀 ID> --password <앱 암호>" >&2
        exit 1
    fi
    STATUS="$(plutil -extract status raw -o - "$WORK/result.json")"
    SUBMISSION="$(plutil -extract id raw -o - "$WORK/result.json")"
    if [ "$STATUS" != "Accepted" ]; then
        echo "공증 결과: $STATUS (제출 ID $SUBMISSION). 이유 보기:" >&2
        echo "  xcrun notarytool log $SUBMISSION --keychain-profile $NOTARY_PROFILE" >&2
        exit 1
    fi
    xcrun stapler staple "$APP"
    xcrun stapler validate "$APP"
    # 다운로드한 앱을 처음 열 때 Gatekeeper가 하는 검사와 같다. "source=Notarized Developer ID"여야 한다.
    spctl --assess --type execute --verbose=2 "$APP"
    ZIP="$ROOT/build/Dachsniff-$VERSION.zip"
    rm -f "$ZIP"
    ditto -c -k --keepParent "$APP" "$ZIP"
    # 설치된 앱이 새 버전을 알아보는 파일(UpdateManifest). 릴리스에 zip과 함께 올린다.
    cat >"$ROOT/build/latest.json" <<JSON
{
  "version": "$VERSION",
  "url": "https://github.com/bananapanya/dachsniff/releases/download/v$VERSION/Dachsniff-$VERSION.zip",
  "sha256": "$(shasum -a 256 "$ZIP" | cut -d' ' -f1)",
  "minimumSystemVersion": "$(/usr/libexec/PlistBuddy -c "Print :LSMinimumSystemVersion" "$PLIST")"
}
JSON
    plutil -convert json -o /dev/null "$ROOT/build/latest.json"
    echo "공증 완료: $ZIP (제출 ID $SUBMISSION)"
fi

echo "빌드 완료: $APP (서명: $IDENTITY)"
