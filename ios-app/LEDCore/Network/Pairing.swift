import CryptoKit
import Foundation
import Security

/// Même dérivation et mêmes signatures que local-core-server/src/server/pairing.ts.
nonisolated struct Pairing: Equatable, Sendable {
    let code: String
    private let bundleKey: SymmetricKey
    private let clientKey: SymmetricKey

    /// nil si la saisie n'est pas un code complet.
    init?(_ input: String) {
        let code = input.uppercased()
            .filter { !$0.isWhitespace && $0 != "-" }
            .replacing("O", with: "0").replacing("I", with: "1").replacing("L", with: "1")
        guard code.count == 16, code.allSatisfy("0123456789ABCDEFGHJKMNPQRSTVWXYZ".contains) else { return nil }
        self.code = code
        func derive(_ info: String) -> SymmetricKey {
            HKDF<SHA256>.deriveKey(
                inputKeyMaterial: SymmetricKey(data: Data(code.utf8)), salt: Data("ledcore-pairing-v1".utf8),
                info: Data(info.utf8), outputByteCount: 32
            )
        }
        bundleKey = derive("bundle")
        clientKey = derive("client")
    }

    func isAuthentic(_ m: CoreManifest) -> Bool {
        guard let signature = Data(hex: m.signature) else { return false }
        let message = "ledcore-bundle-v1\n\(m.sha256)\n\(m.builtAt)\n\(m.size)"
        return HMAC<SHA256>.isValidAuthenticationCode(signature, authenticating: Data(message.utf8), using: bundleKey)
    }

    func sign(method: String, path: String, timestamp: Int, body: Data) -> String {
        let message = "ledcore-request-v1\n\(method)\n\(path)\n\(timestamp)\n\(BundleStore.sha256(body))"
        return HMAC<SHA256>.authenticationCode(for: Data(message.utf8), using: clientKey)
            .map { String(format: "%02x", $0) }.joined()
    }

    // MARK: Trousseau

    private static var item: [CFString: Any] {
        [kSecClass: kSecClassGenericPassword, kSecAttrService: "ledcore", kSecAttrAccount: "pairing-code"]
    }

    static func load() -> Pairing? {
        var result: CFTypeRef?
        let query = item.merging([kSecReturnData: true]) { $1 }
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess, let data = result as? Data else { return nil }
        return Pairing(String(decoding: data, as: UTF8.self))
    }

    static func delete() { SecItemDelete(item as CFDictionary) }

    func save() -> Bool {
        Self.delete()
        let attributes = Self.item.merging([
            kSecValueData: Data(code.utf8), kSecAttrAccessible: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
        ]) { $1 }
        return SecItemAdd(attributes as CFDictionary, nil) == errSecSuccess
    }
}

private nonisolated extension Data {
    init?(hex: String) {
        let digits = Array(hex.utf8)
        guard digits.count.isMultiple(of: 2) else { return nil }
        var bytes: [UInt8] = []
        for i in stride(from: 0, to: digits.count, by: 2) {
            guard let byte = UInt8(String(decoding: digits[i...i + 1], as: UTF8.self), radix: 16) else { return nil }
            bytes.append(byte)
        }
        self.init(bytes)
    }
}
