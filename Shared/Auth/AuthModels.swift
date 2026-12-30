import Foundation

nonisolated struct StoredSession: Codable, Sendable, Equatable, CustomStringConvertible, CustomDebugStringConvertible {
    let accessToken: String
    let refreshToken: String
    let expiresAt: Date
    let userID: String
    let email: String

    var description: String {
        "StoredSession(redacted)"
    }

    var debugDescription: String {
        "StoredSession(redacted)"
    }

    func isExpired(at date: Date, leeway: TimeInterval = 60) -> Bool {
        expiresAt.timeIntervalSince(date) <= leeway
    }
}

nonisolated enum AuthSignUpResult: Sendable, Equatable {
    case signedIn(StoredSession)
    case confirmationRequired(email: String)
}

nonisolated enum AuthDeepLinkResult: Sendable, Equatable {
    case emailConfirmed
    case passwordResetReady(session: StoredSession)
    case ignored
}

nonisolated enum AuthError: Error, LocalizedError, Sendable, Equatable {
    case notConfigured
    case invalidEmail
    case weakPassword
    case invalidCredentials
    case emailNotConfirmed
    case rateLimited
    case sessionExpired
    case invalidDeepLink
    case networkUnavailable
    case deleteFailed
    case keychainFailure
    case unknown

    var errorDescription: String? {
        switch self {
        case .notConfigured:
            "Cloud sync is not configured for this build."
        case .invalidEmail:
            "Enter a valid email address."
        case .weakPassword:
            "Password must be at least 8 characters."
        case .invalidCredentials:
            "Email or password is incorrect."
        case .emailNotConfirmed:
            "Confirm your email address before signing in."
        case .rateLimited:
            "Too many attempts. Please try again later."
        case .sessionExpired:
            "Your session has expired. Sign in again."
        case .invalidDeepLink:
            "This authentication link is invalid or expired. If you already verified your email, try signing in."
        case .networkUnavailable:
            "Network unavailable. Check your connection and try again."
        case .deleteFailed:
            "Could not delete account right now. Please try again."
        case .keychainFailure:
            "Could not access secure session storage."
        case .unknown:
            "Authentication failed. Please try again."
        }
    }
}
