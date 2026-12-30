# swift-keychain

[![CI](https://github.com/mackoj/swift-keychain/actions/workflows/ci.yml/badge.svg)](https://github.com/mackoj/swift-keychain/actions/workflows/ci.yml)
[![Release](https://img.shields.io/github/v/release/mackoj/swift-keychain)](https://github.com/mackoj/swift-keychain/releases)

**[Website](https://mackoj.github.io/swift-keychain/)** ·
**[Architecture rules](docs/architecture-rules.md)** ·
**[Performance](docs/performance.md)** ·
**[Decisions](docs/DECISIONS.md)**

A testable, type-safe keychain and Secure Enclave for Swift, as two
[swift-dependencies](https://github.com/pointfreeco/swift-dependencies) clients.

- **Typed keys.** A `KeychainKey<Value>` knows its account, protection and serialization; call sites never
  spell a raw string. The typed methods are the whole public API: there is no string-keyed `save` or `load`.
- **Opaque secrets.** Values come back as `Secret<Value>`, which prints as `Secret<String>(redacted)`, isn't
  `Codable`, and compares in constant time. `exposeSecret()` is the one way out, and CI tracks every call site.
- **Secure Enclave.** P-256 signing and key agreement with keys that never leave the device, typed by purpose.
- **Testable.** `@DependencyClient` clients: the test value fails on any call you didn't expect; in-memory doubles
  behave like the real store, prompts included.

## Installation

```swift
.package(url: "https://github.com/mackoj/swift-keychain", from: "0.4.1"),
```

| Product | Add it to | Links |
|---|---|---|
| `Keychain` | every module that reads or writes secrets, and their tests | Dependencies |
| `KeychainLive` | the app target only | Security, CryptoKit |
| `KeychainSerialization` | modules opting into swift-serialization | Keychain, swift-serialization |

Without `KeychainLive` in the app, swift-dependencies reports a missing live value at the first use.

Requires Swift 6.2 or later. The package builds in the Swift 6 language mode with strict memory safety
(SE-0458): `unsafe` code is limited to `Secret`'s in-place comparison and Security and CryptoKit's C
boundaries (D-14).

## Keychain

### Declare keys

```swift
import Keychain

extension KeychainKey where Value == String {
  static let authToken = KeychainKey("auth.token")
  static let vaultPassword = KeychainKey("vault.password", authentication: .biometricOrPasscode)
}

extension KeychainKey where Value == Data {
  static let encryptionKey = KeychainKey("crypto.encryption-key", accessibility: .whenUnlockedThisDeviceOnly)
}

struct Credentials: Codable, Sendable { var username: String; var pin: String }

extension KeychainKey where Value == Credentials {
  static let credentials = KeychainKey("user.credentials")  // stored as JSON
}

extension KeychainKey where Value == [String: String] {
  static let vault = KeychainKey("vault")  // stored as JSON
}
```

`String` keys store UTF-8, `Data` keys store bytes as is, `Codable` keys store JSON. For anything else, pass
`encode:` and `decode:`. The default accessibility is `.afterFirstUnlockThisDeviceOnly`.

### swift-serialization (experimental)

The separate `KeychainSerialization` product offers `KeychainKey(serializationJSON:)` for types
conforming to swift-serialization's `CommonSerializable` and `CommonDeserializable`. It is behind the
`Serialization` trait and needs Swift 6.4 and OS 27. Set `SWIFT_SERIALIZATION=1` during every package
resolution and build: this declares the dependency, raises the deployment floor and enables the trait (D-15).
Without it, the dependency is not fetched and the default platform requirements stay unchanged.

Use a swift-keychain revision containing this feature, and add both products to the consuming target:

```swift
.package(url: "https://github.com/mackoj/swift-keychain", branch: "main", traits: ["Serialization"]),
.package(url: "https://github.com/swiftlang/swift-serialization", .upToNextMinor(from: "0.1.0")),
// Target dependencies:
.product(name: "KeychainSerialization", package: "swift-keychain"),
.product(name: "Serialization", package: "swift-serialization"),
```

```swift
import Keychain
import KeychainSerialization
import Serialization

@CommonSerializable
@CommonDeserializable
struct Account: Sendable { let username: String }
let accountKey = KeychainKey<Account>(serializationJSON: "account")
```

Existing `Codable` keys continue to use Foundation's JSON and can read their stored data as before.
The two JSON representations are not guaranteed to match for every type: verify compatibility before using
the new initializer for an existing item. In two shared-machine runs, the credential round trip measured
5,591–7,549 ns with Foundation Codable and 1,374–2,039 ns with swift-serialization 0.1.2 (p50); see
[performance](docs/performance.md) for the setup and limitations.

### Use it

```swift
import Dependencies
import Keychain

struct Session {
  @Dependency(\.keychain) var keychain

  func logIn(token: String) async throws {
    try await keychain.save(Secret(token), for: .authToken)
  }

  func bearer() async throws -> String {
    // exposeSecret: the header needs the token.
    "Bearer \(try await keychain.load(for: .authToken).exposeSecret())"
  }

  func logOut() async throws {
    try await keychain.deleteAll()
  }
}
```

| Method | Behaviour |
|---|---|
| `save(_:for:attributes:)` | Upsert, with the key's protection. `attributes` set the label and comment; omitted, they are kept. |
| `load(for:context:)` | Throws `.itemNotFound` when absent. |
| `loadIfPresent(for:context:)` | `nil` when absent. |
| `delete(for:)`, `deleteAll()` | Succeed when there is nothing to delete. `deleteAll` touches this service only. |
| `rename(_:to:)` | Moves an item to another key without reading it, so it never prompts; replaces the target. |
| `keys()`, `keys(_:)` | The accounts of this service's items, sorted; `keys(_:)` maps them to typed keys. |
| `attributes(for:)` | The item's label and comment, read without its data; `nil` when absent. |
| `updateAttributes(_:for:)` | Replaces the label and comment without rewriting the data; throws `.itemNotFound` when absent. |
| `exists(for:)`, `keys()`, `rename(_:to:)`, `attributes(for:)`, `updateAttributes(_:for:)` | Never prompt, even for protected items. |
| `stream(for:)` | The current value, then each change made through this client. |

To enumerate items, map their accounts back to keys, for example to rename every item of a family (D-11):

```swift
let tokens = try await keychain.keys { account in
  account.hasPrefix("token.") ? KeychainKey<String>(account) : nil
}
```

### Labels and comments

An item can carry a label (the name Keychain Access shows) and a comment. They are read and changed without the
item's data, so neither shows a prompt, even for a protected item. Use them for what you must know without reading
the secret, such as the entries a vault item holds. They are stored in the clear: never put a secret in them.

```swift
try await keychain.save(Secret(vault), for: .vault, attributes: .init(label: "My App vault", comment: "github\nstripe"))
let entries = try await keychain.attributes(for: .vault)?.comment?.split(separator: "\n") ?? []
try await keychain.updateAttributes(.init(label: "My App vault", comment: "github"), for: .vault)
```

A save without `attributes:` keeps the item's label and comment, and `rename(_:to:)` moves them with the item.
`updateAttributes(_:for:)` replaces both: a `nil` field removes it (D-13).

### Protected items

A key with `authentication: .biometric`, `.biometricCurrentSet`, `.biometricOrPasscode` or `.devicePasscode` is
saved with a `SecAccessControl`; the system prompts on each read. To cover several reads with one prompt, evaluate
an `LAContext` yourself and pass it:

```swift
let context = LAContext()
try await context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: "Unlock your vault")
let password = try await keychain.load(for: .vaultPassword, context: AuthContext(context))
```

A cancelled or failed prompt throws `KeychainError.authenticationFailed`.

### Configuration

`liveValue` uses the main bundle identifier as service. For an access group shared with extensions:

```swift
// App entry point
prepareDependencies {
  $0.keychain = .live(service: "com.example.app", accessGroup: "TEAMID.com.example.shared")
}
```

On macOS, the live client uses the data protection keychain, which needs the `keychain-access-groups`
entitlement. For an unsigned tool, pass `dataProtection: false`.

## Secure Enclave

```swift
import Keychain

extension SecureEnclaveKey<Signing> {
  static let deviceIdentity = SecureEnclaveKey("device.identity")
  static let paymentApproval = SecureEnclaveKey("payment.approval", authentication: .biometricCurrentSet)
}

extension SecureEnclaveKey<KeyAgreement> {
  static let sessionAgreement = SecureEnclaveKey("session.agreement")
}

struct DeviceRegistration {
  @Dependency(\.secureEnclave) var secureEnclave

  func register() async throws -> SecureEnclavePublicKey {
    guard secureEnclave.isAvailable() else { throw KeychainError.secureEnclaveUnavailable }
    return try await secureEnclave.publicKeyCreatingIfNeeded(for: .deviceIdentity)
  }

  func approve(_ payment: Data) async throws -> Data {
    try await secureEnclave.sign(payment, with: .paymentApproval)  // DER ECDSA over SHA-256
  }
}
```

- `createKey` replaces any key with the same tag; `publicKeyCreatingIfNeeded` creates one only when missing.
- `sharedSecret(with:using:)` returns the raw ECDH secret as `Secret<Data>`; derive a key from it with HKDF.
- `publicKey.isValidSignature(_:for:)` verifies a signature.
- `sign` only takes a `SecureEnclaveKey<Signing>`, `sharedSecret` a `SecureEnclaveKey<KeyAgreement>`.

The private key never leaves the enclave; the keychain stores its encrypted handle, in the service
`"<service>.secure-enclave"`, so `KeychainClient.deleteAll()` leaves keys alone. The simulator has no
Secure Enclave: `isAvailable()` is `false` and `createKey` throws `.secureEnclaveUnavailable`.

## Testing

```swift
import DependenciesTestSupport
import Keychain
import Testing

@Suite(.dependencies { $0.keychain = .inMemory() })
struct SessionTests {
  @Test func bearerUsesTheSavedToken() async throws {
    let session = Session()

    try await session.logIn(token: "t0k3n")

    #expect(try await session.bearer() == "Bearer t0k3n")
  }
}
```

| Double | Use |
|---|---|
| `testValue` | Default in tests. Any call fails the test, naming the endpoint. |
| `.inMemory(authenticate:prefilling:)` | A working store. `authenticate` decides each simulated prompt. |
| `.noop` | Accepts everything, stores nothing. |
| `.failing(_:)` | Every throwing call throws the given `KeychainError`; `exists` is `false`. |
| `SecureEnclaveClient.inMemory(authenticate:)` | Software P-256 keys; signatures verify. |

```swift
// Prefilled, with every prompt refused
let keychain = try KeychainClient.inMemory(authenticate: { _, _ in false }) {
  try KeychainEntry(Secret("open sesame"), for: .vaultPassword, attributes: .init(label: "Vault"))
}
#expect(try await keychain.attributes(for: .vaultPassword)?.label == "Vault")  // no prompt
await #expect(throws: KeychainError.authenticationFailed) {
  try await keychain.load(for: .vaultPassword)
}

// A keychain that refuses access
withDependencies {
  $0.keychain = .failing(.authenticationFailed)
} operation: { … }
```

Previews get in-memory clients automatically. The string-keyed endpoints and the memberwise initialiser are
`package`, so a test cannot replace one endpoint; build the store it needs from these doubles (D-12).

## Design notes

`docs/PLAN.md` is the specification, `docs/DECISIONS.md` the choices behind it (idempotent delete, what streams
see, how a protected item is replaced, where Secure Enclave handles live). Contributors and coding agents start
from `CLAUDE.md`.

## Development

```sh
scripts/test.sh               # tests (SKIP_LIVE_KEYCHAIN_TESTS=1 skips the real keychain)
scripts/ci.sh --platforms     # the full gate CI runs
scripts/format.sh             # swift-format in place
xcrun swift test --package-path Architecture   # the architecture rules alone
```

- **Architecture rules.** `Architecture/` turns the rules in `CLAUDE.md` and `docs/DECISIONS.md` into tests with
  [swift-llm-check](https://github.com/mackoj/swift-llm-check): the interface never imports Security, every
  `exposeSecret()` says why, `Secret` is never `Codable`, errors carry no bytes, and so on. The list, with why and
  how to fix each, is in [docs/architecture-rules.md](docs/architecture-rules.md).
- **Benchmarks.** `Benchmarks/` measures typed-key coding, `Secret` equality, the in-memory client and the live
  keychain on [package-benchmark](https://github.com/ordo-one/package-benchmark). How to measure and profile a
  change, and what has paid off, is in [docs/performance.md](docs/performance.md).
