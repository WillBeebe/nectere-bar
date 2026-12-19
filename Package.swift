// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "NectereBar",
    platforms: [
        .macOS(.v14),
    ],
    products: [
        .library(
            name: "NectereKit",
            targets: ["NectereKit"]
        ),
    ],
    targets: [
        .target(
            name: "NectereKit",
            path: "Sources/NectereKit"
        ),
        .target(
            name: "NectereBarSurfaces",
            path: "Sources/NectereBar",
            exclude: [
                "ExperimentsView.swift",
                "MeshComponentsView.swift",
                "MeshStore.swift",
                "MeshView.swift",
                "QuotaCore.swift",
                "QuotaRouterView.swift",
                "SystemView.swift",
                "main.swift",
            ],
            sources: [
                "FariOptionsMenuGen.swift",
                "FariNavigationGen.swift",
            ]
        ),
        .testTarget(
            name: "NectereKitTests",
            dependencies: ["NectereKit", "NectereBarSurfaces"],
            path: "Tests/NectereKitTests"
        ),
    ]
)
