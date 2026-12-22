#!/bin/bash
# 지금 버전을 테스트하고 공증해 GitHub에 릴리스한다. 자동 설치가 켜진 앱은 다음 확인 때 새 버전을 받아 종료 시 설치한다.
# 사용: bash Scripts/release.sh <릴리스 노트 파일(Markdown)>
#
# 먼저 Resources/Info.plist의 CFBundleShortVersionString·CFBundleVersion을 올려 main에 커밋하고 푸시해 둔다.
# 올리는 파일은 처음 설치용 Dachsniff-<버전>.dmg, 자동 업데이트용 Dachsniff-<버전>.zip과 latest.json이다.
# latest.json이 빠진 릴리스는 업데이트를 끊는다.
set -euo pipefail

REPO="bananapanya/dachsniff"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
NOTES="${1:-}"
if [ ! -s "$NOTES" ]; then
    echo "사용: bash Scripts/release.sh <릴리스 노트 파일>" >&2
    exit 2
fi
NOTES="$(cd "$(dirname "$NOTES")" && pwd)/$(basename "$NOTES")"
cd "$ROOT"
fail() { echo "$1" >&2; exit 1; }

[ "$(git branch --show-current)" = "main" ] || fail "main 브랜치에서 실행하세요."
[ -z "$(git status --porcelain)" ] || fail "커밋하지 않은 변경이 있습니다."
git fetch --quiet origin main
[ "$(git rev-parse HEAD)" = "$(git rev-parse origin/main)" ] || fail "main이 origin/main과 다릅니다. 먼저 푸시하세요."

VERSION="$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" Resources/Info.plist)"
LATEST="$(gh release view --repo "$REPO" --json tagName --jq .tagName)"
LATEST="${LATEST#v}"
NEWEST="$(printf '%s\n%s\n' "$VERSION" "$LATEST" | sort -V | tail -1)"
if [ "$VERSION" = "$LATEST" ] || [ "$NEWEST" != "$VERSION" ]; then
    fail "Info.plist의 버전($VERSION)이 최신 릴리스($LATEST)보다 높지 않습니다."
fi

# 설치된 앱이 스스로 받는 버전이라, 테스트를 통과한 커밋만 올린다. 매크로 플러그인 경로는 Xcode 없이 빌드할 때 필요하다(CONVENTIONS.md).
PLUGIN=/Library/Developer/CommandLineTools/usr/lib/swift/host/plugins/testing/libTestingMacros.dylib
swift test -Xswiftc -Xfrontend -Xswiftc -load-plugin-library -Xswiftc -Xfrontend -Xswiftc "$PLUGIN"

bash Scripts/build-app.sh release --notarize
bash Scripts/build-dmg.sh --notarize
# gh는 파일을 다 올린 뒤에 릴리스를 공개하므로, zip 없이 latest.json만 보이는 때가 없다.
gh release create "v$VERSION" "build/Dachsniff-$VERSION.dmg" "build/Dachsniff-$VERSION.zip" build/latest.json \
    --repo "$REPO" --target "$(git rev-parse HEAD)" --title "Dachsniff $VERSION" --notes-file "$NOTES"
# 다운로드 페이지(bananapanya.com)가 새 버전을 바로 읽게 한다. 실패해도 하루 안에 스스로 읽는다.
gh workflow run releases.yml --repo bananapanya/bananapanya.com \
    || echo "릴리스는 공개됐지만 사이트 갱신을 시작하지 못했습니다." >&2
