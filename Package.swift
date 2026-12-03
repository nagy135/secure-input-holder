// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "SecureInputHolder",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(
            name: "SecureInputHolder",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("Carbon"),
                .linkedFramework("IOKit"),
            ]
        )
    ]
)
