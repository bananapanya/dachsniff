// swift-tools-version:5.9
import PackageDescription

// SwiftPM(6.4)은 SDKROOT를 링커에 넘기지 않아 실행 파일의 SDK 버전이 최소 지원 버전(13.0)으로 적힌다. 그러면 macOS가
// 앱을 옛 SDK로 만든 것으로 보고 호환 동작을 켠다. `swift`가 정해 준 SDK를 직접 넘긴다(build-app.sh가 결과를 검사한다).
let sdkLinkerSettings: [LinkerSetting] = Context.environment["SDKROOT"].map {
    [.unsafeFlags(["-Xclang-linker", "-isysroot", "-Xclang-linker", $0])]
} ?? []

let package = Package(
    name: "Dachsniff",
    platforms: [.macOS(.v13)],
    targets: [
        // UI와 무관한 모델·로직. 단위 테스트 대상.
        .target(name: "DachsniffCore"),
        // AppKit 앱.
        .executableTarget(name: "Dachsniff", dependencies: ["DachsniffCore"], linkerSettings: sdkLinkerSettings),
        .testTarget(name: "DachsniffCoreTests", dependencies: ["DachsniffCore"]),
        // 창을 띄우지 않고 뷰 컨트롤러의 동작을 확인한다. 스냅샷 모드로 돌아 사용자의 상태를 쓰지 않는다.
        .testTarget(name: "DachsniffUITests", dependencies: ["Dachsniff", "DachsniffCore"]),
    ]
)
