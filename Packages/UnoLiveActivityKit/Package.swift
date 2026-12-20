// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "UnoLiveActivityKit",
    platforms: [
        .iOS(.v17)
    ],
    products: [
        .library(
            name: "UnoLiveActivityKit",
            targets: ["UnoLiveActivityKit"]
        )
    ],
    targets: [
        .target(
            name: "UnoLiveActivityKit"
        )
    ]
)
