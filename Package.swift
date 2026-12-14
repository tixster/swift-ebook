// swift-tools-version: 6.4
// The swift-tools-version declares the minimum version of Swift required to build this package.

import PackageDescription

let settings: [SwiftSetting] = [
    .enableUpcomingFeature("ApproachableConcurrency"),
    .enableUpcomingFeature("ExistentialAny"),
    .enableUpcomingFeature("MemberImportVisibility"),
    .enableUpcomingFeature("InternalImportsByDefault"),
    .swiftLanguageMode(.v6),
]

let package = Package(
    name: "swift-ebook",
    platforms: [
        .macOS(.v12),
        .iOS(.v15),
        .watchOS(.v9),
        .tvOS(.v15),
        .visionOS(.v1),
    ],
    products: [
        .executable(name: "ebook", targets: ["EbookCLI"]),
        .library(name: "EBOOK", targets: ["EBOOK"]),
        .library(name: "EBOOKCore", targets: ["EBOOKCore"]),
        .library(name: "EPUB", targets: ["EPUB"]),
        .library(name: "CBZ", targets: ["CBZ"]),
        .library(name: "EBOOKMarkdown", targets: ["EBOOKMarkdown"]),
        .library(name: "FB2", targets: ["FB2"]),
    ],
    traits: [
        .trait(name: "EPUBFontObfuscation", description: "Read and write obfuscated EPUB fonts.")
    ],
    dependencies: [
        .package(url: "https://github.com/apple/swift-argument-parser.git", from: "1.5.0"),
        .package(url: "https://github.com/swiftlang/swift-markdown.git", from: "0.6.0"),
        .package(url: "https://github.com/tixster/swift-libxml2.git", from: "1.0.0"),
        .package(url: "https://github.com/apple/swift-crypto.git", "4.5.2"..<"6.0.0"),
        .package(url: "https://github.com/weichsel/ZIPFoundation.git", .upToNextMinor(from: "0.9.21")),
    ],
    targets: [
        .target(
            name: "CBZ",
            dependencies: ["EBOOKCore", .product(name: "ZIPFoundation", package: "ZIPFoundation")],
            swiftSettings: settings
        ),
        .target(
            name: "EBOOKMarkdown",
            dependencies: ["EBOOKCore", .product(name: "Markdown", package: "swift-markdown")],
            swiftSettings: settings
        ),
        .executableTarget(
            name: "EbookCLI",
            dependencies: ["EBOOK", .product(name: "ArgumentParser", package: "swift-argument-parser")],
            swiftSettings: settings
        ),
        .target(
            name: "EBOOKCore",
            dependencies: [.product(name: "XML2", package: "swift-libxml2")],
            swiftSettings: settings
        ),
        .target(
            name: "EBOOK",
            dependencies: [
                "EBOOKCore", "EPUB", "FB2", "EBOOKMarkdown", "CBZ",
                .product(name: "ZIPFoundation", package: "ZIPFoundation"),
            ],
            swiftSettings: settings
        ),
        .target(
            name: "EPUB",
            dependencies: [
                "EBOOKCore",
                .product(name: "Crypto", package: "swift-crypto", condition: .when(traits: ["EPUBFontObfuscation"])),
                .product(name: "ZIPFoundation", package: "ZIPFoundation"),
            ],
            swiftSettings: settings,
        ),
        .target(
            name: "FB2",
            dependencies: ["EBOOKCore", .product(name: "ZIPFoundation", package: "ZIPFoundation")],
            swiftSettings: settings,
        ),
        .testTarget(
            name: "EbookTests",
            dependencies: [
                "EBOOK", "EBOOKCore", "EPUB", "FB2", "EBOOKMarkdown", "CBZ",
                .product(name: "ZIPFoundation", package: "ZIPFoundation"),
            ],
            swiftSettings: settings,
        ),
    ]
)
