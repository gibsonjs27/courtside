// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Courtside",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [.library(name: "CourtsideCore", targets: ["CourtsideCore"]),
               .executable(name: "courtside-migrate", targets: ["CourtsideMigrate"])],
    targets: [
        .target(name: "CourtsideCore"),
        .target(name: "CourtsideLegacy", dependencies: ["CourtsideCore"]),
        .executableTarget(name: "CourtsideMigrate", dependencies: ["CourtsideCore", "CourtsideLegacy"]),
        .testTarget(name: "CourtsideCoreTests", dependencies: ["CourtsideCore", "CourtsideLegacy"])
    ]
)
