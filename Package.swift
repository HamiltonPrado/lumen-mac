// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "TubeLimpo",
    platforms: [.macOS(.v26)],
    targets: [
        .executableTarget(
            name: "TubeLimpo",
            path: "Sources/TubeLimpo",
            swiftSettings: [
                .swiftLanguageMode(.v5),
                // código de teste (Testing/) só entra nas compilações de debug: ./build-app.sh --tests
                .define("LUMEN_TESTS", .when(configuration: .debug)),
            ]
        )
    ]
)
