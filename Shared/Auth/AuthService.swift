import Foundation

nonisolated struct AuthService: Sendable {
    static let minimumPasswordLength = 8
    static let confirmRedirectURL = URL(string: "habito://auth/confirm")!
    static let resetRedirectURL = URL(string: "habito://auth/reset")!

    let environment: AppEnvironment
    let client: (any AuthClientProtocol)?
    let sessionStore: any SessionStoreProtocol
    let clock: any Clock

    var isConfigured: Bool {
        environment.isCloudConfigured && client != nil
    }

    init(
        environment: AppEnvironment,
        client: (any AuthClientProtocol)?,
        sessionStore: any SessionStoreProtocol = KeychainSessionStore(),
        clock: any Clock = SystemClock()
    ) {
        self.environment = environment
        self.client = client
        self.sessionStore = sessionStore
        self.clock = clock
    }

    func loadStoredSession() throws -> StoredSession? {
        try sessionStore.load()
    }

    func signUp(email: String, password: String) async throws -> AuthSignUpResult {
        let client = try requireClient()
        let normalized = try validateEmail(email)
        try validatePassword(password)

        let result: AuthSignUpResult
        do {
            result = try await client.signUp(
                email: normalized,
                password: password,
                redirectTo: Self.confirmRedirectURL
            )
        } catch {
            throw mapError(error)
        }

        if case .signedIn(let session) = result {
            try sessionStore.save(session)
        }
        return result
    }

    func signIn(email: String, password: String) async throws -> StoredSession {
        let client = try requireClient()
        let normalized = try validateEmail(email)
        guard !password.isEmpty else {
            throw AuthError.invalidCredentials
        }

        let session: StoredSession
        do {
            session = try await client.signIn(email: normalized, password: password)
        } catch {
            throw mapError(error)
        }

        try sessionStore.save(session)
        return session
    }

    func signOut() async {
        let accessToken = (try? sessionStore.load())?.accessToken
        if environment.isCloudConfigured, let client {
            try? await client.signOut(accessToken: accessToken)
        }
        try? sessionStore.clear()
    }

    func resetPassword(email: String) async throws {
        let client = try requireClient()
        let normalized = try validateEmail(email)
        do {
            try await client.resetPassword(email: normalized, redirectTo: Self.resetRedirectURL)
        } catch {
            throw mapError(error)
        }
    }

    func updatePassword(newPassword: String) async throws {
        let client = try requireClient()
        try validatePassword(newPassword)
        guard let session = try sessionStore.load() else {
            throw AuthError.sessionExpired
        }
        do {
            try await client.updatePassword(accessToken: session.accessToken, newPassword: newPassword)
        } catch {
            throw mapError(error)
        }
    }

    func refreshSession() async throws -> StoredSession {
        let client = try requireClient()
        guard let stored = try sessionStore.load() else {
            throw AuthError.sessionExpired
        }

        let refreshed: StoredSession
        do {
            refreshed = try await client.refreshSession(refreshToken: stored.refreshToken)
        } catch {
            let mapped = mapError(error)
            if mapped == .sessionExpired {
                try? sessionStore.clear()
            }
            throw mapped
        }

        try sessionStore.save(refreshed)
        return refreshed
    }

    func deleteAccount() async throws {
        let client = try requireClient()
        guard let stored = try sessionStore.load() else {
            throw AuthError.sessionExpired
        }

        do {
            try await client.deleteAccount(accessToken: stored.accessToken)
        } catch {
            let mapped = mapError(error, fallback: .deleteFailed)
            throw mapped
        }

        try sessionStore.clear()
    }

    func handleDeepLink(_ url: URL) async throws -> AuthDeepLinkResult {
        guard url.scheme?.lowercased() == "habito",
              url.host?.lowercased() == "auth"
        else {
            return .ignored
        }

        switch url.path {
        case "/confirm":
            let client = try requireClient()
            let session: StoredSession
            do {
                session = try await client.sessionFromDeepLink(url: url)
            } catch {
                throw mapError(error, fallback: .invalidDeepLink)
            }
            try sessionStore.save(session)
            return .emailConfirmed

        case "/reset":
            let client = try requireClient()
            let session: StoredSession
            do {
                session = try await client.sessionFromDeepLink(url: url)
            } catch {
                throw mapError(error, fallback: .invalidDeepLink)
            }
            try sessionStore.save(session)
            return .passwordResetReady(session: session)

        default:
            return .ignored
        }
    }

    private func requireClient() throws -> any AuthClientProtocol {
        guard environment.isCloudConfigured, let client else {
            throw AuthError.notConfigured
        }
        return client
    }

    private func validateEmail(_ raw: String) throws -> String {
        let normalized = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !normalized.isEmpty,
              !normalized.contains(where: { $0.isWhitespace })
        else {
            throw AuthError.invalidEmail
        }

        let parts = normalized.split(separator: "@", omittingEmptySubsequences: false)
        guard parts.count == 2 else {
            throw AuthError.invalidEmail
        }

        let local = parts[0]
        let domain = parts[1]
        guard !local.isEmpty,
              !domain.isEmpty,
              domain.contains("."),
              !domain.hasPrefix("."),
              !domain.hasSuffix(".")
        else {
            throw AuthError.invalidEmail
        }

        return normalized
    }

    private func validatePassword(_ password: String) throws {
        guard password.count >= Self.minimumPasswordLength else {
            throw AuthError.weakPassword
        }
    }

    private func mapError(_ error: any Error, fallback: AuthError = .unknown) -> AuthError {
        if let authError = error as? AuthError {
            return authError
        }
        return fallback
    }
}
