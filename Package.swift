// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "Circuits",
    platforms: [.macOS("15.0")],
    products: [.executable(name: "Circuits", targets: ["Circuits"])],
    targets: [.executableTarget(name: "Circuits")]
)
