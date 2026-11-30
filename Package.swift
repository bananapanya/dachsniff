// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "FinderPlus",
    platforms: [.macOS(.v13)],
    targets: [
        // UI와 무관한 모델·로직. 단위 테스트 대상.
        .target(name: "FinderPlusCore"),
        // AppKit 앱.
        .executableTarget(name: "FinderPlus", dependencies: ["FinderPlusCore"]),
        .testTarget(name: "FinderPlusCoreTests", dependencies: ["FinderPlusCore"]),
    ]
)
