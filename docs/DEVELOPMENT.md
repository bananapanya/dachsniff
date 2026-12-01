# 개발과 배포

## 빌드

```bash
bash Scripts/build-app.sh        # build/Dachsniff.app 생성 (release). Info.plist의 폴더 문서 형식을 확인한다
open build/Dachsniff.app
```

- `bash Scripts/build-app.sh release --register`: 만든 번들을 Launch Services에 다시 알린다(Info.plist를 바꾼 뒤). 폴더 기본 앱은 바꾸지 않는다.
- `SIGN_IDENTITY="Developer ID Application: …" bash Scripts/build-app.sh`: 배포용 인증서로 서명한다(없으면 임시 서명).
  로그인 시 실행과 기본 파일 뷰어는 서명된 앱이 `/Applications`에 있어야 안정적으로 동작한다([README "Finder 대신 쓰기"](../README.md#finder-대신-쓰기)).
- `bash Scripts/build-app.sh release --notarize`: 다른 Mac에 줄 배포용 빌드. 아래 "배포" 참고.
- Xcode에서 열려면 `open Package.swift`
- 단위 테스트: `swift test` (Swift Testing을 쓰므로 Xcode 없이도 실행된다)
- 임시(ad-hoc) 서명이라 다시 빌드하면 문서/데스크탑/다운로드 폴더 접근 권한을 다시 물을 수 있다.
- 퀵서치 색인은 디스크 전체를 읽으므로 **전체 디스크 접근 권한**이 있어야 빠짐없이 찾는다
  (시스템 설정 > 개인정보 보호 및 보안 > 전체 디스크 접근 권한에 Dachsniff 추가). 없으면 보호된 폴더(메일, 사파리 등)를
  건너뛰고, 퀵서치 창 상태 줄에 "읽지 못한 폴더 n개"와 설정 바로가기가 보인다. 다시 빌드하면 권한을 다시 줘야 할 수 있다.

UI 확인용 스냅샷 모드와 작업 규칙은 [CONVENTIONS.md](CONVENTIONS.md).

## 배포

샌드박스 없이 Developer ID 공증으로 배포한다. Mac App Store 샌드박스에서는 전체 디스크 접근이 사실상 불가능하다.

기본 빌드는 임시(ad-hoc) 서명이라 직접 빌드한 Mac에서만 그냥 열린다. 다른 Mac에서 내려받으면 Gatekeeper가 막는다.
배포용은 Developer ID로 서명하고 Apple 공증을 받는다(App Store Connect에 앱을 등록할 필요는 없다).

1. 처음 한 번: Apple 계정에서 앱 암호를 만들고(account.apple.com > 로그인 및 보안 > 앱 암호) 키체인에 공증 프로필로 저장한다.
   `xcrun notarytool store-credentials dachsniff --apple-id <Apple ID> --team-id <팀 ID> --password <앱 암호>`.
   팀 ID는 Developer ID 인증서 이름 끝의 괄호 안 값이다(`security find-identity -v -p codesigning`).
2. `bash Scripts/build-app.sh release --notarize`: 키체인의 Developer ID Application 인증서로 서명(hardened runtime)하고,
   공증을 받아 번들에 붙이고(staple), Gatekeeper 검사(`spctl`)를 한 뒤 `build/Dachsniff-<버전>.zip`을 만든다.
   인증서가 여러 개면 `SIGN_IDENTITY`, 프로필 이름이 다르면 `NOTARY_PROFILE`로 지정한다.
3. 배포 전에 `Resources/Info.plist`의 `CFBundleShortVersionString`·`CFBundleVersion`을 올린다.

hardened runtime에서 따로 필요한 권한(entitlement)은 없다. Apple 이벤트는 받기만 하고(폴더 열기 요청), 다른 앱에 보내지 않는다.
번들 ID `local.dachsniff.Dachsniff`는 공증에 문제가 없지만, 바꾸면 설정(UserDefaults)과 개인정보 보호 권한이 새 앱으로 취급된다.
