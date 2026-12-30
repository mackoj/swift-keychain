#if Serialization
  internal import Foundation
  public import Keychain
  public import Serialization
  internal import SerializationJSON

  extension KeychainKey where Value: CommonSerializable & CommonDeserializable {
    /// A key whose values are stored as JSON using swift-serialization.
    ///
    /// This initializer is opt-in. The existing `Codable` initializer continues to use Foundation's
    /// JSON coder. Check a type's representations before switching an existing item (D-15).
    public init(
      serializationJSON rawValue: String,
      accessibility: KeychainAccessibility = .afterFirstUnlockThisDeviceOnly,
      authentication: KeychainAuthentication = .none
    ) {
      self.init(
        rawValue,
        accessibility: accessibility,
        authentication: authentication,
        encode: { value in
          do {
            return try JSONSerializer().serialize(value) { bytes in
              Data((0..<bytes.byteCount).map { bytes.load(fromByteOffset: $0, as: UInt8.self) })
            }
          } catch {
            throw KeychainError.encodingFailed  // Coder errors can include the value (D-8).
          }
        },
        decode: { data in
          do {
            return try JSONDeserializer().deserialize(Value.self, from: data.span.bytes)
          } catch {
            throw KeychainError.decodingFailed
          }
        }
      )
    }
  }
#endif
