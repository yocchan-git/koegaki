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
    targets: [
        .target(name: "VoiceCore"),
        .executableTarget(name: "VoiceInputApp", dependencies: ["VoiceCore"]),
        .testTarget(name: "VoiceCoreTests", dependencies: ["VoiceCore"]),
    ]
)
