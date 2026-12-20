import Foundation

/// Keeps the `qos_token` from READY and rebuilds it for the next IDENTIFY.
///
/// READY's `qos_token` is base64 protobuf of `DerivedQosData`:
///   message DerivedQosData { bytes claims = 1; bytes signature = 2; uint32 key_id = 3; }
///
/// IDENTIFY sends a `QosToken` wrapping that derived block with the client's own
/// activity flag:
///   message QosToken { ClientProvidedQosData client_provided = 1; DerivedQosData derived = 2; }
///   message ClientProvidedQosData { bool is_active = 1; }
///
/// The derived block is echoed verbatim; it binds the session to the hash of
/// the current auth token, so it is dropped on logout.
enum DiscordQoSToken {
    private static let storeKey = "UnoQoSTokenDerived"

    static func record(_ raw: Any?) {
        guard let raw = raw as? String,
              let data = Data(base64Encoded: raw),
              !data.isEmpty else {
            return
        }

        UserDefaults.standard.set(data.base64EncodedString(), forKey: storeKey)
    }

    static func clear() {
        UserDefaults.standard.removeObject(forKey: storeKey)
    }

    static func identifyToken(isActive: Bool = false) -> String? {
        guard let stored = UserDefaults.standard.string(forKey: storeKey),
              let derived = Data(base64Encoded: stored),
              !derived.isEmpty else {
            return nil
        }

        var message = Data()
        // Field 1, length-delimited: client_provided { is_active }.
        message.append(contentsOf: [0x0A, 0x02, 0x08, isActive ? 0x01 : 0x00])
        // Field 2, length-delimited: the derived block from READY.
        message.append(0x12)
        message.append(contentsOf: varint(UInt64(derived.count)))
        message.append(derived)
        return message.base64EncodedString()
    }

    private static func varint(_ value: UInt64) -> [UInt8] {
        var result: [UInt8] = []
        var remaining = value

        repeat {
            var byte = UInt8(remaining & 0x7F)
            remaining >>= 7
            if remaining != 0 {
                byte |= 0x80
            }
            result.append(byte)
        } while remaining != 0

        return result
    }
}
