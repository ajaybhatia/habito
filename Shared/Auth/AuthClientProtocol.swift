import Foundation

nonisolated protocol AuthClientProtocol: Sendable {
    func signUp(email: String, password: String, redirectTo: URL) async throws -> AuthSignUpResult
    func signIn(email: String, password: String) async throws -> StoredSession
    func signOut(accessToken: String?) async throws
    func resetPassword(email: String, redirectTo: URL) async throws
    func updatePassword(accessToken: String, newPassword: String) async throws
    func refreshSession(refreshToken: String) async throws -> StoredSession
    func deleteAccount(accessToken: String) async throws
    func sessionFromDeepLink(url: URL) async throws -> StoredSession
}
