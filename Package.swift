// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "StradaChat",
    platforms: [.iOS(.v15)],
    products: [
        .library(name: "StradaChat", targets: ["StradaChat"])
    ],
    targets: [
        .target(name: "StradaChat"),
        .testTarget(name: "StradaChatTests", dependencies: ["StradaChat"])
    ]
)
