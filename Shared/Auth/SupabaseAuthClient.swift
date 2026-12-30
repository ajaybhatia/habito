#if canImport(Supabase)
import Foundation
import Supabase

nonisolated struct SupabaseAuthClient: AuthClientProtocol, Sendable {
    private let client: SupabaseClient

    init(supabaseURL: URL, anonKey: String) {
        self.client = SupabaseClient(supabaseURL: supabaseURL, supabaseKey: anonKey)
    }

    init?(environment: AppEnvironment) {
        guard environment.isCloudConfigured,
              let host = environment.supabaseHost,
              let anonKey = environment.supabaseAnonKey
        else {
            return nil
        }

        let urlString = host.hasPrefix("http://") || host.hasPrefix("https://")
            ? host
            : "https://\(host)"
        guard let url = URL(string: urlString) else {
            return nil
        }

        self.init(supabaseURL: url, anonKey: anonKey)
    }

    func signUp(email: String, password: String, redirectTo: URL) async throws -> AuthSignUpResult {
        do {
            let response = try await client.auth.signUp(
                email: email,
                password: password,
                redirectTo: redirectTo
            )
            if let session = response.session {
                return .signedIn(mapSession(session))
            }
            return .confirmationRequired(email: email)
        } catch {
            throw mapError(error)
        }
    }

    func signIn(email: String, password: String) async throws -> StoredSession {
        do {
            let session = try await client.auth.signIn(email: email, password: password)
            return mapSession(session)
        } catch {
            throw mapError(error)
        }
    }

    func signOut(accessToken: String?) async throws {
        do {
            try await client.auth.signOut()
        } catch {
            throw mapError(error)
        }
    }

    func resetPassword(email: String, redirectTo: URL) async throws {
        do {
            try await client.auth.resetPasswordForEmail(email, redirectTo: redirectTo)
        } catch {
            throw mapError(error)
        }
    }

    func updatePassword(accessToken: String, newPassword: String) async throws {
        do {
            try await client.auth.update(user: UserAttributes(password: newPassword))
        } catch {
            throw mapError(error)
        }
    }

    func refreshSession(refreshToken: String) async throws -> StoredSession {
        do {
            let session = try await client.auth.refreshSession(refreshToken: refreshToken)
            return mapSession(session)
        } catch {
            throw mapError(error, fallback: .sessionExpired)
        }
    }

    func deleteAccount(accessToken: String) async throws {
        do {
            try await client.functions.invoke(
                "delete-account",
                options: FunctionInvokeOptions(
                    method: .post,
                    headers: ["Authorization": "Bearer \(accessToken)"]
                )
            )
        } catch let FunctionsError.httpError(code, _) where code == 401 {
            throw AuthError.sessionExpired
        } catch {
            throw mapError(error, fallback: .deleteFailed)
        }
    }

    func sessionFromDeepLink(url: URL) async throws -> StoredSession {
        do {
            if let tokens = Self.extractImplicitTokens(from: url) {
                let session = try await client.auth.setSession(
                    accessToken: tokens.accessToken,
                    refreshToken: tokens.refreshToken
                )
                return mapSession(session)
            }
            let session = try await client.auth.session(from: url)
            return mapSession(session)
        } catch {
            throw mapError(error, fallback: .invalidDeepLink)
        }
    }

    private static func extractImplicitTokens(from url: URL) -> (accessToken: String, refreshToken: String)? {
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
            return nil
        }

        var params: [String: String] = [:]
        if let fragment = components.fragment,
           let fragmentComponents = URLComponents(string: "?\(fragment)"),
           let items = fragmentComponents.queryItems {
            for item in items {
                if let value = item.value {
                    params[item.name] = value
                }
            }
        }
        if let items = components.queryItems {
            for item in items {
                if let value = item.value, params[item.name] == nil {
                    params[item.name] = value
                }
            }
        }

        guard let accessToken = params["access_token"], !accessToken.isEmpty,
              let refreshToken = params["refresh_token"], !refreshToken.isEmpty
        else {
            return nil
        }
        return (accessToken, refreshToken)
    }

    private func mapSession(_ session: Session) -> StoredSession {
        StoredSession(
            accessToken: session.accessToken,
            refreshToken: session.refreshToken,
            expiresAt: Date(timeIntervalSince1970: session.expiresAt),
            userID: session.user.id.uuidString.lowercased(),
            email: session.user.email ?? ""
        )
    }

    private func mapError(_ error: any Error, fallback: AuthError = .unknown) -> AuthError {
        if let authError = error as? AuthError {
            return authError
        }
        if error is URLError {
            return .networkUnavailable
        }
        if let apiError = error as? Supabase.AuthError {
            switch apiError {
            case .sessionMissing:
                return .sessionExpired
            case .api(_, let errorCode, _, _):
                switch errorCode {
                case .invalidCredentials:
                    return .invalidCredentials
                case .emailNotConfirmed:
                    return .emailNotConfirmed
                case .overRequestRateLimit, .overEmailSendRateLimit:
                    return .rateLimited
                case .sessionExpired, .sessionNotFound, .refreshTokenNotFound:
                    return .sessionExpired
                case .weakPassword:
                    return .weakPassword
                case ErrorCode("email_address_invalid"):
                    return .invalidEmail
                default:
                    return fallback
                }
            default:
                return fallback
            }
        }
        return fallback
    }
}
#endif
