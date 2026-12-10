// swift-tools-version: 6.0
import PackageDescription
let package = Package(name: "TimerDomain", platforms: [.macOS(.v14)], products: [.library(name: "TimerDomain", targets: ["TimerDomain"])], targets: [.target(name: "TimerDomain"), .testTarget(name: "TimerDomainTests", dependencies: ["TimerDomain"])])
