// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "MDPreviewCore",
    platforms: [.macOS(.v13)],
    products: [
        .library(name: "MDPreviewCore", targets: ["MDPreviewCore"]),
    ],
    dependencies: [
        // Apple's GitHub Flavored Markdown fork of cmark (C, no transitive dependencies).
        .package(url: "https://github.com/swiftlang/swift-cmark.git", exact: "0.9.0"),
    ],
    targets: [
        .target(
            name: "MDPreviewCore",
            dependencies: [
                .product(name: "cmark-gfm", package: "swift-cmark"),
                .product(name: "cmark-gfm-extensions", package: "swift-cmark"),
            ]
        ),
        .testTarget(name: "MDPreviewCoreTests", dependencies: ["MDPreviewCore"]),
    ]
)
