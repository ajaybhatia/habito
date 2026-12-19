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

    static func storeURL(
        for appGroupID: String,
        fileManager: FileManager = .default
    ) -> URL {
        containerURL(for: appGroupID, fileManager: fileManager)
            .appendingPathComponent(storeFileName, isDirectory: false)
    }

    static func userDefaults(for appGroupID: String) -> UserDefaults {
        UserDefaults(suiteName: appGroupID) ?? .standard
    }
}
