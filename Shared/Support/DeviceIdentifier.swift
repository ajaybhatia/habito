import Foundation
import Security

nonisolated enum DeviceIdentifier {
    private static let defaultService = "com.ajaybhatia.habito.device-id"
    private static let defaultAccount = "install-id"

    static func loadOrCreate(
        service: String = defaultService,
        account: String = defaultAccount,
        defaults: UserDefaults? = nil
    ) -> String {
        if let existing = readKeychain(service: service, account: account) {
            return existing
        }

        if let mirrored = defaults?.string(forKey: "deviceID"),
           !mirrored.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            _ = writeKeychain(mirrored, service: service, account: account)
            return mirrored
        }

        let created = UUID().uuidString.lowercased()
        _ = writeKeychain(created, service: service, account: account)
        defaults?.set(created, forKey: "deviceID")
        return created
    }

    private static func readKeychain(service: String, account: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess,
              let data = result as? Data,
              let value = String(data: data, encoding: .utf8),
              !value.isEmpty
        else {
            return nil
        }
        return value
    }

    private static func writeKeychain(_ value: String, service: String, account: String) -> Bool {
        guard let data = value.data(using: .utf8) else { return false }
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        let attributes: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
        ]
        let updateStatus = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        if updateStatus == errSecSuccess {
            return true
        }
        var addQuery = query
        for (key, val) in attributes {
            addQuery[key] = val
        }
        return SecItemAdd(addQuery as CFDictionary, nil) == errSecSuccess
    }
}
