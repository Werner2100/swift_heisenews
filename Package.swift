// swift-tools-version: 6.0
import PackageDescription

let package = Package(
  name: "HeiseNews",
  platforms: [
    .macOS(.v15)
  ],
  products: [
    .library(
      name: "HeiseNewsCore",
      targets: ["HeiseNewsCore"]
    ),
    .executable(
      name: "HeiseNews",
      targets: ["HeiseNews"]
    ),
  ],
  targets: [
    .target(
      name: "HeiseNewsCore",
      linkerSettings: [
        .linkedLibrary("sqlite3")
      ]
    ),
    .executableTarget(
      name: "HeiseNews",
      dependencies: ["HeiseNewsCore"]
    ),
    .testTarget(
      name: "HeiseNewsTests",
      dependencies: ["HeiseNewsCore"]
    ),
  ]
)
