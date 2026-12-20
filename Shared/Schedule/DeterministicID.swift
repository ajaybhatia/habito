import CryptoKit
import Foundation

/// RFC 4122 SHA-1 UUIDv5 generator with fixed namespaces for Habito logical keys.
nonisolated enum DeterministicID {
    static let habitCheckInNamespace = UUID(uuidString: "a3f0c812-5d47-4e9b-8b1a-1f4e6d8c9a01")!
    static let stepCheckInNamespace = UUID(uuidString: "b4e1d923-6e58-4fa0-9c2b-205f7e9dab02")!

    static func uuidV5(namespace: UUID, name: String) -> UUID {
        var hasher = Insecure.SHA1()
        withUnsafeBytes(of: namespace.uuid) { hasher.update(bufferPointer: $0) }
        hasher.update(data: Data(name.utf8))
        var bytes = Array(hasher.finalize().prefix(16))

        // Set version 5 (0101) in high nibble of byte 6.
        bytes[6] = (bytes[6] & 0x0F) | 0x50
        // Set RFC 4122 variant (10xx) in high bits of byte 8.
        bytes[8] = (bytes[8] & 0x3F) | 0x80

        return UUID(uuid: (
            bytes[0], bytes[1], bytes[2], bytes[3],
            bytes[4], bytes[5], bytes[6], bytes[7],
            bytes[8], bytes[9], bytes[10], bytes[11],
            bytes[12], bytes[13], bytes[14], bytes[15]
        ))
    }

    static func habitCheckInID(habitID: UUID, dayKey: DayKey) -> UUID {
        uuidV5(
            namespace: habitCheckInNamespace,
            name: "\(habitID.uuidString.lowercased())|\(dayKey.rawValue)"
        )
    }

    static func stepCheckInID(stepID: UUID, dayKey: DayKey) -> UUID {
        uuidV5(
            namespace: stepCheckInNamespace,
            name: "\(stepID.uuidString.lowercased())|\(dayKey.rawValue)"
        )
    }
}
