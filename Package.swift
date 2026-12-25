// swift-tools-version:5.9
import PackageDescription

// The Swift SDK lives in swift/. Swift Package Manager needs this file at the repository root.
let package = Package(
    name: "GenderRecognition",
    platforms: [.iOS(.v15), .macOS(.v12), .tvOS(.v15), .watchOS(.v8)],
    products: [
        .library(name: "GenderRecognition", targets: ["GenderRecognition"]),
    ],
    targets: [
        .target(name: "GenderRecognition", path: "swift/Sources/GenderRecognition"),
        .testTarget(
            name: "GenderRecognitionTests",
            dependencies: ["GenderRecognition"],
            path: "swift/Tests/GenderRecognitionTests"
        ),
    ]
)
