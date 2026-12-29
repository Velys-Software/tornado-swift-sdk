// swift-tools-version:5.9
//
// Tornado API Swift SDK
// Homepage:      https://tornadoapi.io
// Documentation: https://docs.tornadoapi.io
// Repository:    https://github.com/Velys-Software/tornado-swift-sdk
// License:       MIT
// Keywords:      tornado, youtube, spotify, video download, audio extraction, api client, sdk
import PackageDescription

let package = Package(
    name: "TornadoAPI",
    platforms: [
        .macOS(.v12),
        .iOS(.v15),
    ],
    products: [
        .library(name: "TornadoAPI", targets: ["TornadoAPI"]),
    ],
    targets: [
        .target(name: "TornadoAPI"),
        .testTarget(name: "TornadoAPITests", dependencies: ["TornadoAPI"],
                    resources: [.copy("documented_fields.json")]),
    ]
)
