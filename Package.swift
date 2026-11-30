// swift-tools-version:5.7
import PackageDescription

let package = Package(
    name: "MacLimpio",
    platforms: [
        .macOS(.v11)
    ],
    targets: [
        .executableTarget(
            name: "MacLimpio",
            path: "Sources/MacLimpio",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("SwiftUI"),
                .linkedFramework("CryptoKit"),
                .linkedFramework("CoreServices")
            ]
        )
    ]
)
