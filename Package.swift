// swift-tools-version: 6.4
import PackageDescription

let package = Package(
  name: "ECR",
  platforms: [.macOS(.v26)],
  targets: [
    .target(
      name: "MacStats", cSettings: [.unsafeFlags(["-fobjc-arc"])],
      linkerSettings: [.linkedFramework("IOKit")]),
    .executableTarget(name: "ECR", dependencies: ["MacStats"]),
    .testTarget(name: "ECRTests", dependencies: ["ECR"]),
  ]
)
