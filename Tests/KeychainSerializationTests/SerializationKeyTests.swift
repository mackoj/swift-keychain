import Foundation
import Keychain
import KeychainSerialization
import Testing

#if Serialization
  import Serialization

  @CommonSerializable
  @CommonDeserializable
  struct Account: Codable, Equatable, Sendable {
    var name: String
    var pin: Int
    var note: String?
    var scopes: [String]
  }
#else
  struct Account: Codable, Equatable, Sendable {
    var name: String
    var pin: Int
    var note: String?
    var scopes: [String]
  }
#endif

private let account = Account(name: "ada", pin: 1815, note: nil, scopes: ["read", "write"])

struct CodableDefaultTests {
  @Test func codableKeyStillReadsAndWritesFoundationJSON() throws {
    let key = KeychainKey<Account>("account")
    let stored = try key.encode(account)

    #expect(try JSONDecoder().decode(Account.self, from: stored) == account)
    #expect(try key.decode(JSONEncoder().encode(account)) == account)
  }
}

#if Serialization
  struct SerializationKeyTests {
    let codable = KeychainKey<Account>("account")
    let serialized = KeychainKey<Account>(serializationJSON: "account")

    @Test func roundTripsThroughTheStore() async throws {
      let keychain = KeychainClient.inMemory()

      try await keychain.save(Secret(account), for: serialized)

      #expect(try await keychain.load(for: serialized) == Secret(account))
    }

    @Test(arguments: [nil, "a note"] as [String?])
    func readsWhatACodableKeyStoredAndBack(note: String?) async throws {
      let keychain = KeychainClient.inMemory()
      var value = account
      value.note = note

      try await keychain.save(Secret(value), for: codable)
      let upgraded = try await keychain.load(for: serialized)
      try await keychain.save(upgraded, for: serialized)

      #expect(upgraded == Secret(value))
      #expect(try await keychain.load(for: codable) == Secret(value))
    }

    @Test(arguments: ["", "{", #"{"name":"ada"}"#, "\u{0}"])
    func undecodableBytesThrowDecodingFailed(stored: String) async throws {
      let keychain = KeychainClient.inMemory()

      try await keychain.save(Secret(Data(stored.utf8)), for: KeychainKey<Data>("account"))

      await #expect(throws: KeychainError.decodingFailed) {
        try await keychain.load(for: serialized)
      }
    }

    @Test func unencodableValueThrowsEncodingFailed() {
      let key = KeychainKey<Double>(serializationJSON: "ratio")

      #expect(throws: KeychainError.encodingFailed) { try key.encode(.nan) }
    }

    @Test func keepsTheProtectionItIsGiven() {
      let key = KeychainKey<Account>(
        serializationJSON: "account",
        accessibility: .whenUnlockedThisDeviceOnly,
        authentication: .devicePasscode
      )

      #expect(key.accessibility == .whenUnlockedThisDeviceOnly)
      #expect(key.authentication == .devicePasscode)
    }
  }
#endif
