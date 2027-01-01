// swift-tools-version: 6.4
import PackageDescription

let package = Package(
  name: "ECR",
  platforms: [.macOS(.v26)],
  targets: [
    .binaryTarget(
      name: "Sparkle",
      url: "https://github.com/sparkle-project/Sparkle/releases/download/2.11.2/Sparkle-for-Swift-Package-Manager.zip",
      checksum: "0510ce38ba0f7404ea1898c90eb6126990f995fca74e6d0e6145651e5896fa68"),
    .target(
      name: "MacStats", cSettings: [.unsafeFlags(["-fobjc-arc"])],
      linkerSettings: [.linkedFramework("IOKit")]),
    .executableTarget(name: "ECR", dependencies: ["MacStats", "Sparkle"],
      linkerSettings: [.unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"])]),
    .testTarget(name: "ECRTests", dependencies: ["ECR"]),
  ]
)
