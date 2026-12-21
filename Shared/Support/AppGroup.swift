import Foundation

nonisolated enum AppGroup {
    static let storeFileName = "Habito.store"

    static func containerURL(
        for appGroupID: String,
        fileManager: FileManager = .default
    ) -> URL {
        if let groupURL = fileManager.containerURL(forSecurityApplicationGroupIdentifier: appGroupID) {
            return groupURL
        }
        let appSupport = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? fileManager.temporaryDirectory
        return appSupport.appendingPathComponent("Habito", isDirectory: true)
    }

    static func storeLocation(
        for appGroupID: String,
        fileManager: FileManager = .default,
        allowFallback: Bool = {
            #if DEBUG
            true
            #else
            false
            #endif
        }()
    ) -> (url: URL, usedAppGroup: Bool)? {
        if let groupURL = fileManager.containerURL(forSecurityApplicationGroupIdentifier: appGroupID) {
            return (groupURL.appendingPathComponent(storeFileName, isDirectory: false), true)
        }
        guard allowFallback,
              let appSupport = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
        else {
            return nil
        }
        let fallbackURL = appSupport
            .appendingPathComponent("Habito", isDirectory: true)
            .appendingPathComponent(storeFileName, isDirectory: false)
        return (fallbackURL, false)
    }

    static func userDefaults(for appGroupID: String) -> UserDefaults {
        UserDefaults(suiteName: appGroupID) ?? .standard
    }
}
