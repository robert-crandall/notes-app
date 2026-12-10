// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "NotesApp",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "NotesApp", targets: ["NotesApp"])
    ],
    targets: [
        .executableTarget(
            name: "NotesApp",
            path: "Sources/NotesApp",
            resources: [
                .copy("Resources/EditorBundle")
            ]
        ),
        .testTarget(
            name: "NotesAppTests",
            dependencies: ["NotesApp"],
            path: "Tests/NotesAppTests"
        )
    ]
)
