import Foundation
import Security

struct StoredCredential {
    var username: String
    var password: String
}

struct KeychainError: LocalizedError {
    let operation: String
    let status: OSStatus

    var errorDescription: String? {
        return "\(operation) failed: \(KeychainError.message(for: status))"
    }

    private static func message(for status: OSStatus) -> String {
        if let text = SecCopyErrorMessageString(status, nil) {
            return text as String
        }
        return "OSStatus \(status)"
    }
}

/// Stores request secrets in the login keychain. Documents never contain
/// passwords or bearer tokens.
final class CredentialStore {
    static let shared = CredentialStore()

    private let service = "com.agentjim.RestedReloaded"
    private let basicKind = "basic"
    private let bearerKind = "bearer"

    private init() {}

    // MARK: - Basic credentials

    func saveBasic(documentID: String, username: String, password: String) throws {
        let payload: [String: String] = ["username": username, "password": password]
        let data = try JSONSerialization.data(withJSONObject: payload, options: [])
        try save(data: data, account: account(documentID: documentID, kind: basicKind))
    }

    func loadBasic(documentID: String) -> StoredCredential? {
        guard let data = loadData(account: account(documentID: documentID, kind: basicKind)),
              let object = try? JSONSerialization.jsonObject(with: data, options: []),
              let dictionary = object as? [String: Any] else {
            return nil
        }
        let username = dictionary["username"] as? String ?? ""
        let password = dictionary["password"] as? String ?? ""
        return StoredCredential(username: username, password: password)
    }

    // MARK: - Bearer tokens

    func saveBearer(documentID: String, token: String) throws {
        guard let data = token.data(using: .utf8) else {
            throw KeychainError(operation: "Saving token", status: errSecParam)
        }
        try save(data: data, account: account(documentID: documentID, kind: bearerKind))
    }

    func loadBearer(documentID: String) -> String? {
        guard let data = loadData(account: account(documentID: documentID, kind: bearerKind)) else {
            return nil
        }
        return String(data: data, encoding: .utf8)
    }

    // MARK: - Deletion

    func deleteBasic(documentID: String) {
        delete(account: account(documentID: documentID, kind: basicKind))
    }

    func deleteBearer(documentID: String) {
        delete(account: account(documentID: documentID, kind: bearerKind))
    }

    func deleteAll(documentID: String) {
        deleteBasic(documentID: documentID)
        deleteBearer(documentID: documentID)
    }

    // MARK: - Keychain primitives

    private func account(documentID: String, kind: String) -> String {
        return "\(documentID):\(kind)"
    }

    private func save(data: Data, account: String) throws {
        delete(account: account)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlock,
            kSecValueData as String: data
        ]
        let status = SecItemAdd(query as CFDictionary, nil)
        guard status == errSecSuccess else {
            throw KeychainError(operation: "Saving credential", status: status)
        }
    }

    private func loadData(account: String) -> Data? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess else { return nil }
        return result as? Data
    }

    private func delete(account: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        _ = SecItemDelete(query as CFDictionary)
    }
}
