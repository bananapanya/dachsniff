// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "Dachsniff",
    platforms: [.macOS(.v13)],
    targets: [
        // UI와 무관한 모델·로직. 단위 테스트 대상.
        .target(name: "DachsniffCore"),
        // AppKit 앱.
        .executableTarget(name: "Dachsniff", dependencies: ["DachsniffCore"]),
        .testTarget(name: "DachsniffCoreTests", dependencies: ["DachsniffCore"]),
        // 창을 띄우지 않고 뷰 컨트롤러의 동작을 확인한다. 스냅샷 모드로 돌아 사용자의 상태를 쓰지 않는다.
        .testTarget(name: "DachsniffUITests", dependencies: ["Dachsniff", "DachsniffCore"]),
    ]
)
