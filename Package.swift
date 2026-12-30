// swift-tools-version: 6.2
import PackageDescription

// Swift 6.2 is the floor: `.strictMemorySafety()` (SE-0458) and `.treatAllWarnings(as:)` (SE-0480)
// are 6.2 manifest APIs. Swift 6 language mode already gives complete strict concurrency checking.
let swiftSettings: [SwiftSetting] = [
  .strictMemorySafety(),
  .enableUpcomingFeature("ExistentialAny"),
  .enableUpcomingFeature("InternalImportsByDefault"),
  .enableUpcomingFeature("MemberImportVisibility"),
  .enableUpcomingFeature("NonisolatedNonsendingByDefault"),
  .enableUpcomingFeature("InferIsolatedConformances"),
  .treatAllWarnings(as: .error),
]

// SwiftPM cannot inspect enabled traits in the manifest; opt-in builds raise the deployment floor.
let serialization = Context.environment["SWIFT_SERIALIZATION"] == "1"

let package = Package(
  name: "swift-keychain",
  platforms: serialization
    ? [.iOS("27"), .macOS("27"), .tvOS("27"), .watchOS("27"), .visionOS("27")]
    : [.iOS(.v16), .macOS(.v13), .tvOS(.v16), .watchOS(.v9), .visionOS(.v1)],
  products: [
    .library(name: "Keychain", targets: ["Keychain"]),
    .library(name: "KeychainLive", targets: ["KeychainLive"]),
    .library(name: "KeychainSerialization", targets: ["KeychainSerialization"]),
  ],
  traits: [
    .trait(name: "Serialization", description: "Set SWIFT_SERIALIZATION=1 to enable."),
    .default(enabledTraits: serialization ? ["Serialization"] : []),
  ],
  dependencies: [
    .package(url: "https://github.com/pointfreeco/swift-dependencies", from: "1.9.0")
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
    // Interface: the clients, typed keys, `Secret`, errors and in-memory test doubles.
    // Never imports Security, so feature modules and their tests don't link it.
    .target(
      name: "Keychain",
      dependencies: [
        .product(name: "Dependencies", package: "swift-dependencies"),
        .product(name: "DependenciesMacros", package: "swift-dependencies"),
      ],
      swiftSettings: swiftSettings
    ),
    // Live implementations backed by Security.framework and CryptoKit. Link from the app target only.
    .target(
      name: "KeychainLive",
      dependencies: [
        "Keychain",
        .product(name: "Dependencies", package: "swift-dependencies"),
      ],
      swiftSettings: swiftSettings
    ),
    .target(
      name: "KeychainSerialization",
      dependencies: ["Keychain"] + serializationProducts,
      swiftSettings: swiftSettings
    ),
    .testTarget(
      name: "KeychainSerializationTests",
      dependencies: ["Keychain", "KeychainSerialization"] + serializationProducts,
      swiftSettings: swiftSettings
    ),
    .testTarget(
      name: "KeychainTests",
      dependencies: [
        "Keychain",
        .product(name: "DependenciesTestSupport", package: "swift-dependencies"),
      ],
      swiftSettings: swiftSettings
    ),
    .testTarget(
      name: "KeychainLiveTests",
      dependencies: [
        "Keychain",
        "KeychainLive",
      ],
      swiftSettings: swiftSettings
    ),
  ],
  swiftLanguageModes: [.v6]
)

var serializationProducts: [Target.Dependency] {
  guard serialization else { return [] }
  return ["Serialization", "SerializationJSON"].map { name in
    .product(
      name: name,
      package: "swift-serialization",
      condition: .when(traits: ["Serialization"])
    )
  }
}
