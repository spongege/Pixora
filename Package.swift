// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "Pixora",
    platforms: [
        .macOS(.v14),
        .iOS(.v17)
    ],
    products: [
        .library(name: "PixoraCore", targets: ["PixoraCore"]),
        .library(name: "PixoraEmulation", targets: ["PixoraEmulation"]),
        .library(name: "PixoraRenderAudio", targets: ["PixoraRenderAudio"]),
        .library(name: "PixoraInput", targets: ["PixoraInput"]),
        .executable(name: "Pixora", targets: ["PixoraApp"])
    ],
    targets: [
        .target(
            name: "PixoraCCores",
            path: "Sources/PixoraCCores",
            publicHeadersPath: "include",
            cSettings: [
                .define("PIXORA_ENABLE_LIBRETRO", to: "1")
            ]
        ),
        .target(
            name: "PixoraCore",
            dependencies: [],
            path: "Sources/PixoraCore",
            resources: [.copy("Resources/Collection")],
            linkerSettings: [.linkedLibrary("sqlite3")]
        ),
        .target(
            name: "PixoraEmulation",
            dependencies: ["PixoraCCores", "PixoraCore"],
            path: "Sources/PixoraEmulation"
        ),
        .target(
            name: "PixoraRenderAudio",
            dependencies: ["PixoraCCores", "PixoraCore", "PixoraEmulation"],
            path: "Sources/PixoraRenderAudio"
        ),
        .target(
            name: "PixoraInput",
            dependencies: ["PixoraCore"],
            path: "Sources/PixoraInput"
        ),
        .executableTarget(
            name: "PixoraApp",
            dependencies: [
                "PixoraCore",
                "PixoraEmulation",
                "PixoraRenderAudio",
                "PixoraInput"
            ],
            path: "Sources/PixoraApp"
        ),
        .testTarget(
            name: "PixoraCoreTests",
            dependencies: ["PixoraCore", "PixoraEmulation", "PixoraCCores", "PixoraInput"],
            path: "Tests/PixoraCoreTests"
        )
    ],
    cLanguageStandard: .c11
)
