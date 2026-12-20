// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "SpotPinyin",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .library(name: "SpotPinyinCore", targets: ["SpotPinyinCore"]),
        .executable(name: "spotpinyin", targets: ["spotpinyin"]),
        .executable(name: "SpotPinyinLauncher", targets: ["SpotPinyinLauncher"])
    ],
    targets: [
        .target(
            name: "SpotPinyinCore",
            dependencies: [],
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("CoreServices"),
                .linkedFramework("Foundation"),
                .linkedFramework("ImageIO"),
                .linkedFramework("UniformTypeIdentifiers")
            ]
        ),
        .executableTarget(
            name: "SpotPinyinLauncher",
            dependencies: [],
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("Foundation")
            ]
        ),
        .executableTarget(
            name: "spotpinyin",
            dependencies: ["SpotPinyinCore"]
        ),
        .testTarget(
            name: "SpotPinyinTests",
            dependencies: ["SpotPinyinCore", "SpotPinyinLauncher"]
        )
    ]
)
