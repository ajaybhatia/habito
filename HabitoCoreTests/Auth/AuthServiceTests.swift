import Foundation
import Testing

private final class InMemorySessionStore: SessionStoreProtocol, @unchecked Sendable {
    private let lock = NSLock()
    private var stored: StoredSession?
    private(set) var saveCount = 0
    private(set) var clearCount = 0

    init(initial: StoredSession? = nil) {
        self.stored = initial
    }

    func load() throws -> StoredSession? {
        lock.withLock { stored }
    }

    func save(_ session: StoredSession) throws {
        lock.withLock {
            stored = session
            saveCount += 1
        }
    }

    func clear() throws {
        lock.withLock {
            stored = nil
            clearCount += 1
        }
    }
}

private final class MockAuthClient: AuthClientProtocol, @unchecked Sendable {
    private let lock = NSLock()

    var signUpResult: Result<AuthSignUpResult, any Error> = .failure(AuthError.unknown)
    var signInResult: Result<StoredSession, any Error> = .failure(AuthError.unknown)
    var signOutError: (any Error)?
    var resetPasswordError: (any Error)?
    var updatePasswordError: (any Error)?
    var refreshSessionResult: Result<StoredSession, any Error> = .failure(AuthError.unknown)
    var deleteAccountError: (any Error)?
    var deepLinkResult: Result<StoredSession, any Error> = .failure(AuthError.invalidDeepLink)

    private(set) var lastRedirectURL: URL?
    private(set) var lastEmail: String?
    private(set) var lastAccessToken: String?
    private(set) var lastRefreshToken: String?
    private(set) var lastNewPassword: String?
    private(set) var signOutCallCount = 0
    private(set) var deleteAccountCallCount = 0

    func signUp(email: String, password: String, redirectTo: URL) async throws -> AuthSignUpResult {
        let result = lock.withLock {
            lastEmail = email
            lastRedirectURL = redirectTo
            return signUpResult
        }
        return try result.get()
    }

    func signIn(email: String, password: String) async throws -> StoredSession {
        let result = lock.withLock {
            lastEmail = email
            return signInResult
        }
        return try result.get()
    }

    func signOut(accessToken: String?) async throws {
        let error = lock.withLock {
            signOutCallCount += 1
            lastAccessToken = accessToken
            return signOutError
        }
        if let error {
            throw error
        }
    }

    func resetPassword(email: String, redirectTo: URL) async throws {
        let error = lock.withLock {
            lastEmail = email
            lastRedirectURL = redirectTo
            return resetPasswordError
        }
        if let error {
            throw error
        }
    }

    func updatePassword(accessToken: String, newPassword: String) async throws {
        let error = lock.withLock {
            lastAccessToken = accessToken
            lastNewPassword = newPassword
            return updatePasswordError
        }
        if let error {
            throw error
        }
    }

    func refreshSession(refreshToken: String) async throws -> StoredSession {
        let result = lock.withLock {
            lastRefreshToken = refreshToken
            return refreshSessionResult
        }
        return try result.get()
    }

    func deleteAccount(accessToken: String) async throws {
        let error = lock.withLock {
            deleteAccountCallCount += 1
            lastAccessToken = accessToken
            return deleteAccountError
        }
        if let error {
            throw error
        }
    }

    func sessionFromDeepLink(url: URL) async throws -> StoredSession {
        let result = lock.withLock { deepLinkResult }
        return try result.get()
    }
}

private struct RawLeakingError: Error, LocalizedError {
    var errorDescription: String? { "SECRET_TOKEN_XYZ user@example.com uid-123" }
}

struct AuthServiceTests {
    private static let configuredEnv = AppEnvironment(
        supabaseHost: "example.supabase.co",
        supabaseAnonKey: "anon-placeholder-key"
    )
    private static let guestEnv = AppEnvironment()

    private static let sampleSession = StoredSession(
        accessToken: "access-token-1",
        refreshToken: "refresh-token-1",
        expiresAt: Date(timeIntervalSince1970: 1_800_000_000),
        userID: "user-123",
        email: "person@example.com"
    )

    private static let refreshedSession = StoredSession(
        accessToken: "access-token-2",
        refreshToken: "refresh-token-2",
        expiresAt: Date(timeIntervalSince1970: 1_800_003_600),
        userID: "user-123",
        email: "person@example.com"
    )

    @Test func validatesEmailAndPasswordBeforeCallingClient() async {
        let client = MockAuthClient()
        let store = InMemorySessionStore()
        let service = AuthService(environment: Self.configuredEnv, client: client, sessionStore: store)

        for badEmail in ["", "   ", "not-an-email", "a@b", "a@.com", "a@b.", "a b@example.com", "a@b@c.com"] {
            await #expect(throws: AuthError.invalidEmail) {
                try await service.signUp(email: badEmail, password: "validPassword1")
            }
            await #expect(throws: AuthError.invalidEmail) {
                try await service.signIn(email: badEmail, password: "validPassword1")
            }
            await #expect(throws: AuthError.invalidEmail) {
                try await service.resetPassword(email: badEmail)
            }
        }

        await #expect(throws: AuthError.weakPassword) {
            try await service.signUp(email: "person@example.com", password: "short7!")
        }
        await #expect(throws: AuthError.weakPassword) {
            try await service.updatePassword(newPassword: "1234567")
        }
        await #expect(throws: AuthError.invalidCredentials) {
            try await service.signIn(email: "person@example.com", password: "")
        }
        #expect(client.lastEmail == nil)
    }

    @Test func guestModeReturnsNotConfigured() async throws {
        let client = MockAuthClient()
        let store = InMemorySessionStore(initial: Self.sampleSession)
        let service = AuthService(environment: Self.guestEnv, client: client, sessionStore: store)

        #expect(!service.isConfigured)

        await #expect(throws: AuthError.notConfigured) {
            try await service.signUp(email: "person@example.com", password: "validPassword1")
        }
        await #expect(throws: AuthError.notConfigured) {
            try await service.signIn(email: "person@example.com", password: "validPassword1")
        }
        await #expect(throws: AuthError.notConfigured) {
            try await service.resetPassword(email: "person@example.com")
        }
        await #expect(throws: AuthError.notConfigured) {
            try await service.updatePassword(newPassword: "validPassword1")
        }
        await #expect(throws: AuthError.notConfigured) {
            try await service.refreshSession()
        }
        await #expect(throws: AuthError.notConfigured) {
            try await service.deleteAccount()
        }
        let confirmURL = try #require(URL(string: "habito://auth/confirm#access_token=abc"))
        await #expect(throws: AuthError.notConfigured) {
            try await service.handleDeepLink(confirmURL)
        }
    }

    @Test func signUpSignedInPersistsSessionAndUsesConfirmRedirect() async throws {
        let client = MockAuthClient()
        client.signUpResult = .success(.signedIn(Self.sampleSession))
        let store = InMemorySessionStore()
        let service = AuthService(environment: Self.configuredEnv, client: client, sessionStore: store)

        let result = try await service.signUp(email: "  Person@Example.COM ", password: "validPassword1")
        #expect(result == .signedIn(Self.sampleSession))
        #expect(client.lastEmail == "person@example.com")
        #expect(client.lastRedirectURL == AuthService.confirmRedirectURL)
        #expect(try store.load() == Self.sampleSession)
    }

    @Test func signUpConfirmationRequiredDoesNotPersistSession() async throws {
        let client = MockAuthClient()
        client.signUpResult = .success(.confirmationRequired(email: "person@example.com"))
        let store = InMemorySessionStore()
        let service = AuthService(environment: Self.configuredEnv, client: client, sessionStore: store)

        let result = try await service.signUp(email: "person@example.com", password: "validPassword1")
        #expect(result == .confirmationRequired(email: "person@example.com"))
        #expect(try store.load() == nil)
        #expect(store.saveCount == 0)
    }

    @Test func signInSuccessPersistsSession() async throws {
        let client = MockAuthClient()
        client.signInResult = .success(Self.sampleSession)
        let store = InMemorySessionStore()
        let service = AuthService(environment: Self.configuredEnv, client: client, sessionStore: store)

        let session = try await service.signIn(email: "person@example.com", password: "validPassword1")
        #expect(session == Self.sampleSession)
        #expect(try store.load() == Self.sampleSession)
    }

    @Test func signInInvalidCredentialsAndUnconfirmedDoNotPersist() async throws {
        let client = MockAuthClient()
        let store = InMemorySessionStore()
        let service = AuthService(environment: Self.configuredEnv, client: client, sessionStore: store)

        client.signInResult = .failure(AuthError.invalidCredentials)
        await #expect(throws: AuthError.invalidCredentials) {
            try await service.signIn(email: "person@example.com", password: "wrongPassword")
        }
        #expect(try store.load() == nil)

        client.signInResult = .failure(AuthError.emailNotConfirmed)
        await #expect(throws: AuthError.emailNotConfirmed) {
            try await service.signIn(email: "person@example.com", password: "validPassword1")
        }
        #expect(try store.load() == nil)
    }

    @Test func signOutAlwaysClearsSessionEvenWhenRemoteFails() async throws {
        let client = MockAuthClient()
        client.signOutError = RawLeakingError()
        let store = InMemorySessionStore(initial: Self.sampleSession)
        let service = AuthService(environment: Self.configuredEnv, client: client, sessionStore: store)

        await service.signOut()
        #expect(client.signOutCallCount == 1)
        #expect(client.lastAccessToken == Self.sampleSession.accessToken)
        #expect(try store.load() == nil)
        #expect(store.clearCount == 1)
    }

    @Test func resetAndUpdatePasswordFlow() async throws {
        let client = MockAuthClient()
        let store = InMemorySessionStore(initial: Self.sampleSession)
        let service = AuthService(environment: Self.configuredEnv, client: client, sessionStore: store)

        try await service.resetPassword(email: " Person@Example.com ")
        #expect(client.lastEmail == "person@example.com")
        #expect(client.lastRedirectURL == AuthService.resetRedirectURL)

        try await service.updatePassword(newPassword: "newValidPassword1")
        #expect(client.lastAccessToken == Self.sampleSession.accessToken)
        #expect(client.lastNewPassword == "newValidPassword1")
    }

    @Test func updatePasswordWithoutSessionThrowsSessionExpired() async {
        let client = MockAuthClient()
        let store = InMemorySessionStore()
        let service = AuthService(environment: Self.configuredEnv, client: client, sessionStore: store)

        await #expect(throws: AuthError.sessionExpired) {
            try await service.updatePassword(newPassword: "newValidPassword1")
        }
    }

    @Test func refreshSessionUpdatesStoredSessionOnSuccess() async throws {
        let client = MockAuthClient()
        client.refreshSessionResult = .success(Self.refreshedSession)
        let store = InMemorySessionStore(initial: Self.sampleSession)
        let service = AuthService(environment: Self.configuredEnv, client: client, sessionStore: store)

        let updated = try await service.refreshSession()
        #expect(updated == Self.refreshedSession)
        #expect(client.lastRefreshToken == Self.sampleSession.refreshToken)
        #expect(try store.load() == Self.refreshedSession)
    }

    @Test func refreshSessionClearsStoreOn401SessionExpired() async throws {
        let client = MockAuthClient()
        client.refreshSessionResult = .failure(AuthError.sessionExpired)
        let store = InMemorySessionStore(initial: Self.sampleSession)
        let service = AuthService(environment: Self.configuredEnv, client: client, sessionStore: store)

        await #expect(throws: AuthError.sessionExpired) {
            try await service.refreshSession()
        }
        #expect(try store.load() == nil)
    }

    @Test func deleteAccountClearsSessionOnlyOnSuccess() async throws {
        let client = MockAuthClient()
        let store = InMemorySessionStore(initial: Self.sampleSession)
        let service = AuthService(environment: Self.configuredEnv, client: client, sessionStore: store)

        client.deleteAccountError = RawLeakingError()
        await #expect(throws: AuthError.deleteFailed) {
            try await service.deleteAccount()
        }
        #expect(try store.load() == Self.sampleSession)
        #expect(store.clearCount == 0)

        client.deleteAccountError = nil
        try await service.deleteAccount()
        #expect(client.deleteAccountCallCount == 2)
        #expect(client.lastAccessToken == Self.sampleSession.accessToken)
        #expect(try store.load() == nil)
        #expect(store.clearCount == 1)
    }

    @Test func handleDeepLinkRoutesConfirmResetExpiredAndUnrelated() async throws {
        let client = MockAuthClient()
        client.deepLinkResult = .success(Self.sampleSession)
        let store = InMemorySessionStore()
        let service = AuthService(environment: Self.configuredEnv, client: client, sessionStore: store)

        let confirmURL = try #require(URL(string: "habito://auth/confirm#access_token=abc"))
        let confirmResult = try await service.handleDeepLink(confirmURL)
        #expect(confirmResult == .emailConfirmed)
        #expect(try store.load() == Self.sampleSession)

        try store.clear()
        let resetURL = try #require(URL(string: "habito://auth/reset#access_token=abc"))
        let resetResult = try await service.handleDeepLink(resetURL)
        #expect(resetResult == .passwordResetReady(session: Self.sampleSession))
        #expect(try store.load() == Self.sampleSession)

        client.deepLinkResult = .failure(AuthError.sessionExpired)
        await #expect(throws: AuthError.sessionExpired) {
            try await service.handleDeepLink(resetURL)
        }

        let unrelatedURL = try #require(URL(string: "https://example.com/auth/confirm"))
        let unrelatedResult = try await service.handleDeepLink(unrelatedURL)
        #expect(unrelatedResult == .ignored)

        let otherHabitoURL = try #require(URL(string: "habito://habits/today"))
        let otherResult = try await service.handleDeepLink(otherHabitoURL)
        #expect(otherResult == .ignored)
    }

    @Test func storedSessionRedactsSecretsAndErrorsAreSafe() {
        #expect(!String(describing: Self.sampleSession).contains(Self.sampleSession.accessToken))
        #expect(!String(describing: Self.sampleSession).contains(Self.sampleSession.refreshToken))
        #expect(!String(describing: Self.sampleSession).contains(Self.sampleSession.email))
        #expect(!String(describing: Self.sampleSession).contains(Self.sampleSession.userID))
        #expect(!String(reflecting: Self.sampleSession).contains(Self.sampleSession.accessToken))

        let allErrors: [AuthError] = [
            .notConfigured,
            .invalidEmail,
            .weakPassword,
            .invalidCredentials,
            .emailNotConfirmed,
            .rateLimited,
            .sessionExpired,
            .invalidDeepLink,
            .networkUnavailable,
            .deleteFailed,
            .keychainFailure,
            .unknown,
        ]
        for error in allErrors {
            let description = error.errorDescription ?? ""
            #expect(!description.isEmpty)
        }
    }
}
