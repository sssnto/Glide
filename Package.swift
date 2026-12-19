// swift-tools-version: 6.0
import PackageDescription
let package = Package(name: "ZoetCore", platforms: [.macOS(.v13)], products: [.library(name: "ZoetCore", targets: ["ZoetCore"])], targets: [.target(name: "ZoetCore", path: "Zoet/Core"), .testTarget(name: "ZoetCoreTests", dependencies: ["ZoetCore"], path: "Tests")])
