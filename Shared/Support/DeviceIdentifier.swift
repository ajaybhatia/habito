import Foundation
import Security

nonisolated enum DeviceIdentifier {
    enum KeychainLookupResult: Sendable, Equatable {
        case found(String)
        case notFound
        case error(OSStatus)
    }

    static let defaultsKey = "deviceID"
    private static let defaultService = "com.ajaybhatia.habito.device-id"
    private static let defaultAccount = "install-id"

    static func loadOrCreate(
        service: String = defaultService,
        account: String = defaultAccount,
        defaults: UserDefaults? = nil
    ) -> String {
        loadOrCreate(
            defaults: defaults,
            readKeychain: { readKeychain(service: service, account: account) },
            writeKeychain: { writeKeychain($0, service: service, account: account) }
        )
    }

    static func loadOrCreate(
        defaults: UserDefaults?,
        readKeychain: () -> KeychainLookupResult,
        writeKeychain: (String) -> Bool,
        generateID: () -> String = { UUID().uuidString.lowercased() }
    ) -> String {
        let mirroredRaw = defaults?.string(forKey: defaultsKey)
        let mirrored = mirroredRaw?.trimmingCharacters(in: .whitespacesAndNewlines)
        let validMirrored = (mirrored?.isEmpty == false) ? mirrored : nil

        switch readKeychain() {
        case .found(let existing):
            if defaults?.string(forKey: defaultsKey) != existing {
                defaults?.set(existing, forKey: defaultsKey)
            }
            return existing

        case .notFound:
            if let validMirrored {
                if writeKeychain(validMirrored), mirroredRaw != validMirrored {
                    defaults?.set(validMirrored, forKey: defaultsKey)
                }
                return validMirrored
            }

            let created = generateID()
            if writeKeychain(created) {
                defaults?.set(created, forKey: defaultsKey)
            }
            return created

        case .error:
            // Avoid rotating or overwriting persisted state on transient Keychain failures.
            if let validMirrored {
                return validMirrored
            }
            return generateID()
        }
    }

    private static func readKeychain(service: String, account: String) -> KeychainLookupResult {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound {
            return .notFound
        }
        guard status == errSecSuccess else {
            return .error(status)
        }
        guard let data = result as? Data,
              let value = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines),
              !value.isEmpty
        else {
            return .error(errSecDecode)
        }
        return .found(value)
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
        guard updateStatus == errSecItemNotFound else {
            return false
        }
        var addQuery = query
        for (key, val) in attributes {
            addQuery[key] = val
        }
        return SecItemAdd(addQuery as CFDictionary, nil) == errSecSuccess
    }
}
