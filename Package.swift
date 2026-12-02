// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "VoiceInput",
    platforms: [.macOS(.v14), .iOS(.v17)],
    products: [
        // ドメイン層。Foundationのみに依存し、将来のiOS版でもそのまま使う
        .library(name: "VoiceCore", targets: ["VoiceCore"]),
        // macOSメニューバーアプリ
        .executable(name: "VoiceInputApp", targets: ["VoiceInputApp"]),
    ],
    dependencies: [
        // 自動アップデート。VoiceCore には入れない(Foundationのみの規約)
        .package(url: "https://github.com/sparkle-project/Sparkle", from: "2.6.0"),
    ],
    targets: [
        .target(name: "VoiceCore"),
        .executableTarget(
            name: "VoiceInputApp",
            dependencies: [
                "VoiceCore",
                .product(name: "Sparkle", package: "Sparkle"),
            ]
        ),
        // 開発用: 清書の effort を比べる(アプリには含まれない)。README の「開発」を参照
        .executableTarget(name: "compare-effort", dependencies: ["VoiceCore"], path: "Sources/CompareEffort"),
        .testTarget(name: "VoiceCoreTests", dependencies: ["VoiceCore"]),
    ]
)
