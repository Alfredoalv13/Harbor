import Foundation
import Security

/// Read-only API keys for revenue and traffic sources. They live in the macOS Keychain, never in files or the web view.
public enum Keychain {
    public static let service = "dev.example.harbor"
    public static let sources = ["lemonsqueezy", "stripe", "ga", "plausible", "github"]

    @discardableResult
    public static func save(_ source: String, secret: String) -> Bool {
        guard sources.contains(source), let data = secret.trimmingCharacters(in: .whitespacesAndNewlines).data(using: .utf8), !data.isEmpty else { return false }
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: source]
        SecItemDelete(q as CFDictionary)
        var add = q; add[kSecValueData as String] = data
        return SecItemAdd(add as CFDictionary, nil) == errSecSuccess
    }
    public static func delete(_ source: String) {
        guard sources.contains(source) else { return }
        SecItemDelete([kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: source] as CFDictionary)
    }
    /// Which sources have a key. The values themselves are never sent to the web view.
    public static func stored() -> [String] {
        sources.filter {
            let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: $0, kSecReturnAttributes as String: true]
            return SecItemCopyMatching(q as CFDictionary, nil) == errSecSuccess
        }
    }

    /// The stored key, for the connectors only. It never goes to the web view.
    public static func secret(_ source: String) -> String? {
        guard sources.contains(source) else { return nil }
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: source, kSecReturnData as String: true]
        var out: AnyObject?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let d = out as? Data else { return nil }
        return String(data: d, encoding: .utf8)
    }
}
