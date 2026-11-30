// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "SwiftJWW",
    products: [
        .library(name: "SwiftJWW", targets: ["SwiftJWW"]),
        .executable(name: "jww2dxf", targets: ["jww2dxf"]),
    ],
    dependencies: [
        // Only the tests use it: they read the writer's DXF the way a consumer does.
        .package(
            url: "https://github.com/SecondMouseAU/SwiftDXF.git", .upToNextMinor(from: "0.6.1"))
    ],
    targets: [
        .target(name: "SwiftJWW"),
        .executableTarget(name: "jww2dxf", dependencies: ["SwiftJWW"]),
        .testTarget(
            name: "SwiftJWWTests",
            dependencies: ["SwiftJWW", .product(name: "SwiftDXF", package: "SwiftDXF")]),
    ]
)
