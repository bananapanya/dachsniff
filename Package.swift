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
    ]
)
