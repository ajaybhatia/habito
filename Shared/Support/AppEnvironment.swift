import Foundation

nonisolated struct AppEnvironment: Sendable, Equatable {
    static let defaultAppGroupID = "group.com.ajaybhatia.habito"

    let appGroupID: String
    let supabaseHost: String?
    let supabaseAnonKey: String?

    var isCloudConfigured: Bool {
        supabaseHost != nil && supabaseAnonKey != nil
    }

    init(
        appGroupID: String = AppEnvironment.defaultAppGroupID,
        supabaseHost: String? = nil,
        supabaseAnonKey: String? = nil
    ) {
        self.appGroupID = Self.normalized(appGroupID) ?? Self.defaultAppGroupID
        self.supabaseHost = Self.normalized(supabaseHost)
        self.supabaseAnonKey = Self.normalized(supabaseAnonKey)
    }

    init(infoDictionary: [String: Any]) {
        let groupID = infoDictionary["HabitoAppGroupID"] as? String
        let host = infoDictionary["HabitoSupabaseHost"] as? String
        let anonKey = infoDictionary["HabitoSupabaseAnonKey"] as? String
        self.init(
            appGroupID: groupID ?? Self.defaultAppGroupID,
            supabaseHost: host,
            supabaseAnonKey: anonKey
        )
    }

    static func fromBundle(_ bundle: Bundle = .main) -> AppEnvironment {
        AppEnvironment(infoDictionary: bundle.infoDictionary ?? [:])
    }

    private static func normalized(_ raw: String?) -> String? {
        guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty,
              !trimmed.hasPrefix("$(")
        else {
            return nil
        }
        return trimmed
    }
}
