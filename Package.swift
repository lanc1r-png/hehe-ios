// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "YumeCore",
    platforms: [.iOS(.v16), .macOS(.v14)],
    products: [.library(name: "YumeCore", targets: ["YumeCore"])],
    targets: [
        .target(name: "YumeCore", path: "CorePackage/Sources/YumeCore"),
        .testTarget(name: "YumeCoreTests", dependencies: ["YumeCore"], path: "CorePackage/Tests/YumeCoreTests")
    ]
)
