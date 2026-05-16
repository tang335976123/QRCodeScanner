// swift-tools-version:5.5
import PackageDescription

let package = Package(
    name: "TLQRCodeScanner",
    platforms: [
        .iOS(.v14)
    ],
    products: [
        .library(
            name: "TLQRCodeScanner",
            targets: ["TLQRCodeScanner"]
        )
    ],
    targets: [
        .target(
            name: "TLQRCodeScanner",
            path: "QRCodeScanner/Classes",
            linkerSettings: [
                .linkedFramework("AVFoundation"),
                .linkedFramework("PhotosUI"),
                .linkedFramework("AudioToolbox")
            ]
        )
    ],
    swiftLanguageVersions: [.v5]
)
