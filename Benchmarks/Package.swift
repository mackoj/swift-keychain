// swift-tools-version: 6.2
import PackageDescription

// swift-keychain's benchmarks, on ordo-one/benchmark (https://www.swift.org/blog/benchmarks/).
// A separate package so the benchmark dependency never reaches the library's clients. Run from the
// repository root: `xcrun swift package --package-path Benchmarks benchmark`.
// The library's strict settings (see ../Package.swift), for first-party code here too.
let swiftSettings: [SwiftSetting] = [
  .strictMemorySafety(),
  .enableUpcomingFeature("ExistentialAny"),
  .enableUpcomingFeature("InternalImportsByDefault"),
  .enableUpcomingFeature("MemberImportVisibility"),
  .treatAllWarnings(as: .error),
]
let serialization = Context.environment["SWIFT_SERIALIZATION"] == "1"

let package = Package(
  name: "Benchmarks",
  platforms: [serialization ? .macOS("27") : .macOS(.v15)],
  dependencies: [
    .package(
      name: "swift-keychain",
      path: "..",
      traits: serialization ? ["Serialization"] : [.defaults]
    ),
    .package(url: "https://github.com/ordo-one/benchmark", from: "1.47.1"),
  ]
    + (serialization
      ? [
        .package(
          url: "https://github.com/swiftlang/swift-serialization.git",
          .upToNextMinor(from: "0.1.0")
        )
      ]
      : []),
  targets: [
    .executableTarget(
      name: "KeychainBenchmarks",
      dependencies: [
        .product(name: "Benchmark", package: "benchmark"),
        .product(name: "Keychain", package: "swift-keychain"),
        .product(name: "KeychainLive", package: "swift-keychain"),
      ]
        + (serialization
          ? [
            .product(name: "KeychainSerialization", package: "swift-keychain"),
            .product(name: "Serialization", package: "swift-serialization"),
          ] : []),
      path: "Benchmarks/KeychainBenchmarks",
      swiftSettings: swiftSettings + (serialization ? [.define("SERIALIZATION")] : []),
      plugins: [
        .plugin(name: "BenchmarkPlugin", package: "benchmark")
      ]
    ),
    // Reads two `benchmark --format markdown` outputs and prints each benchmark's p50 before and after.
    .executableTarget(name: "p50", path: "Tools/P50", swiftSettings: swiftSettings),
    // Reads an exported Time Profiler table and prints the hottest functions (scripts/profile.sh).
    .executableTarget(name: "hotspots", path: "Tools/Hotspots", swiftSettings: swiftSettings),
  ],
  swiftLanguageModes: [.v6]
)
