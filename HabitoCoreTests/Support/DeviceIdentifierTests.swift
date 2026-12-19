import Foundation
import Security
import Testing

struct DeviceIdentifierTests {
    private func makeDefaults() throws -> (UserDefaults, String) {
        let suiteName = "com.ajaybhatia.habito.tests.deviceid.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        return (defaults, suiteName)
    }

    @Test func returnsExistingKeychainIDAndMirrorsToDefaults() throws {
        let (defaults, suiteName) = try makeDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }
        var writeCalled = false

        let id = DeviceIdentifier.loadOrCreate(
            defaults: defaults,
            readKeychain: { .found("existing-id") },
            writeKeychain: { _ in
                writeCalled = true
                return true
            },
            generateID: { "new-id" }
        )

        #expect(id == "existing-id")
        #expect(defaults.string(forKey: DeviceIdentifier.defaultsKey) == "existing-id")
        #expect(!writeCalled)
    }

    @Test func createsAndPersistsIDWhenNotFoundAndKeychainWriteSucceeds() throws {
        let (defaults, suiteName) = try makeDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }
        var written: String?

        let id = DeviceIdentifier.loadOrCreate(
            defaults: defaults,
            readKeychain: { .notFound },
            writeKeychain: { value in
                written = value
                return true
            },
            generateID: { "generated-id" }
        )

        #expect(id == "generated-id")
        #expect(written == "generated-id")
        #expect(defaults.string(forKey: DeviceIdentifier.defaultsKey) == "generated-id")
    }

    @Test func doesNotPersistToDefaultsWhenKeychainWriteFails() throws {
        let (defaults, suiteName) = try makeDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let id = DeviceIdentifier.loadOrCreate(
            defaults: defaults,
            readKeychain: { .notFound },
            writeKeychain: { _ in false },
            generateID: { "generated-id" }
        )

        #expect(id == "generated-id")
        #expect(defaults.string(forKey: DeviceIdentifier.defaultsKey) == nil)
    }

    @Test func restoresTrimmedDefaultsFallbackWhenKeychainNotFound() throws {
        let (defaults, suiteName) = try makeDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }
        defaults.set("  mirrored-id \n", forKey: DeviceIdentifier.defaultsKey)
        var written: String?

        let id = DeviceIdentifier.loadOrCreate(
            defaults: defaults,
            readKeychain: { .notFound },
            writeKeychain: { value in
                written = value
                return true
            },
            generateID: { "should-not-generate" }
        )

        #expect(id == "mirrored-id")
        #expect(written == "mirrored-id")
        #expect(defaults.string(forKey: DeviceIdentifier.defaultsKey) == "mirrored-id")
    }

    @Test func transientKeychainErrorKeepsDefaultsWithoutOverwriting() throws {
        let (defaults, suiteName) = try makeDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }
        defaults.set("persisted-id", forKey: DeviceIdentifier.defaultsKey)
        var writeCalled = false

        let id = DeviceIdentifier.loadOrCreate(
            defaults: defaults,
            readKeychain: { .error(errSecInteractionNotAllowed) },
            writeKeychain: { _ in
                writeCalled = true
                return true
            },
            generateID: { "should-not-generate" }
        )

        #expect(id == "persisted-id")
        #expect(!writeCalled)
        #expect(defaults.string(forKey: DeviceIdentifier.defaultsKey) == "persisted-id")
    }

    @Test func transientKeychainErrorWithoutDefaultsDoesNotClobberState() throws {
        let (defaults, suiteName) = try makeDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }
        var writeCalled = false

        let id = DeviceIdentifier.loadOrCreate(
            defaults: defaults,
            readKeychain: { .error(errSecInteractionNotAllowed) },
            writeKeychain: { _ in
                writeCalled = true
                return true
            },
            generateID: { "ephemeral-id" }
        )

        #expect(id == "ephemeral-id")
        #expect(!writeCalled)
        #expect(defaults.string(forKey: DeviceIdentifier.defaultsKey) == nil)
    }
}
