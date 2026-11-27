// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "JarvisGlass",
    platforms: [
        .macOS(.v15)
    ],
    products: [
        .executable(name: "JarvisGlass", targets: ["JarvisGlass"])
    ],
    targets: [
        .executableTarget(
            name: "JarvisGlass",
            path: "Sources/JarvisGlass",
            swiftSettings: [
                .swiftLanguageMode(.v6)
            ]
        )
    ]
)
