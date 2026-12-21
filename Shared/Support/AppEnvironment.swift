import Foundation

nonisolated struct AppEnvironment: Sendable, Equatable {
    static let defaultAppGroupID = "group.com.ajaybhatia.habito"

    let appGroupID: String
    let supabaseHost: String?
    let supabaseAnonKey: String?

    var isCloudConfigured: Bool {
        supabaseHost != nil && supabaseAnonKey != nil
    }

    var supabaseURL: URL? {
        guard let rawHost = supabaseHost else { return nil }
        var candidate = rawHost
        while candidate.hasSuffix("/") {
            candidate.removeLast()
        }
        guard !candidate.isEmpty else { return nil }

        let withScheme = candidate.contains("://") ? candidate : "https://\(candidate)"
        guard let components = URLComponents(string: withScheme),
              let scheme = components.scheme?.lowercased(),
              let host = components.host?.lowercased(),
              !host.isEmpty,
              components.user == nil,
              components.password == nil,
              components.query == nil,
              components.fragment == nil
        else {
            return nil
        }

        switch scheme {
        case "https":
            return components.url
        case "http":
            let localHosts: Set<String> = ["localhost", "127.0.0.1", "::1", "[::1]"]
            return localHosts.contains(host) ? components.url : nil
        default:
            return nil
        }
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
              !trimmed.contains("$(")
        else {
            return nil
        }
        return trimmed
    }
}
