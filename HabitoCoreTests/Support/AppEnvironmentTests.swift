import Foundation
import Testing

struct AppEnvironmentTests {
    @Test func defaultsToGuestModeWhenKeysMissing() {
        let env = AppEnvironment(infoDictionary: [:])
        #expect(env.appGroupID == AppEnvironment.defaultAppGroupID)
        #expect(env.supabaseHost == nil)
        #expect(env.supabaseAnonKey == nil)
        #expect(!env.isCloudConfigured)
    }

    @Test func ignoresEmptyWhitespaceAndUnexpandedPlaceholders() {
        let env = AppEnvironment(infoDictionary: [
            "HabitoAppGroupID": "   ",
            "HabitoSupabaseHost": "$(HABITO_SUPABASE_HOST)",
            "HabitoSupabaseAnonKey": " \n ",
        ])
        #expect(env.appGroupID == AppEnvironment.defaultAppGroupID)
        #expect(env.supabaseHost == nil)
        #expect(env.supabaseAnonKey == nil)
        #expect(!env.isCloudConfigured)
    }

    @Test func requiresBothHostAndKeyForCloudConfiguration() {
        let hostOnly = AppEnvironment(infoDictionary: [
            "HabitoSupabaseHost": "example.supabase.co",
            "HabitoSupabaseAnonKey": "",
        ])
        let keyOnly = AppEnvironment(infoDictionary: [
            "HabitoSupabaseHost": "",
            "HabitoSupabaseAnonKey": "anon-placeholder",
        ])
        #expect(!hostOnly.isCloudConfigured)
        #expect(!keyOnly.isCloudConfigured)
    }

    @Test func parsesCustomAppGroupAndCloudKeys() {
        let env = AppEnvironment(infoDictionary: [
            "HabitoAppGroupID": " group.com.example.habito ",
            "HabitoSupabaseHost": " example.supabase.co ",
            "HabitoSupabaseAnonKey": " anon-key-value ",
        ])
        #expect(env.appGroupID == "group.com.example.habito")
        #expect(env.supabaseHost == "example.supabase.co")
        #expect(env.supabaseAnonKey == "anon-key-value")
        #expect(env.isCloudConfigured)
    }
}
