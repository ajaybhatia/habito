import Foundation
import Testing

struct AppAppearanceTests {
    @Test func persistsAndRestoresAppearanceAcrossReads() throws {
        let suiteName = "com.ajaybhatia.habito.tests.appearance.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        #expect(AppAppearance.load(from: defaults) == .system)

        AppAppearance.dark.save(to: defaults)
        #expect(AppAppearance.load(from: defaults) == .dark)

        AppAppearance.light.save(to: defaults)
        #expect(AppAppearance.load(from: defaults) == .light)

        AppAppearance.system.save(to: defaults)
        #expect(AppAppearance.load(from: defaults) == .system)

        defaults.set("invalid", forKey: AppAppearance.storageKey)
        #expect(AppAppearance.load(from: defaults) == .system)
    }
}
