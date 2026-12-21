import Foundation
#if canImport(LocalAuthentication)
import LocalAuthentication
#endif

nonisolated enum BiometricAvailability: Equatable, Sendable {
    case available
    case unavailable(reason: String)
}

nonisolated enum BiometricAuthResult: Equatable, Sendable {
    case authenticated
    case cancelled
    case failed
    case unavailable(reason: String)
}

nonisolated protocol BiometricAuthProtocol: Sendable {
    func availability() -> BiometricAvailability
    func authenticate(reason: String) async -> BiometricAuthResult
}

#if canImport(LocalAuthentication)
nonisolated final class LocalAuthenticationClient: BiometricAuthProtocol, Sendable {
    static let passcodeUnavailableMessage = "Set a device passcode in Settings to enable App Lock."
    static let lockoutMessage = "Biometric unlock is temporarily locked. Try again using your passcode."
    static let genericUnavailableMessage = "Authentication is unavailable on this device."

    init() {}

    func availability() -> BiometricAvailability {
        let context = LAContext()
        var error: NSError?
        if context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) {
            return .available
        }
        return .unavailable(reason: Self.sanitizedUnavailableReason(for: error))
    }

    func authenticate(reason: String) async -> BiometricAuthResult {
        let context = LAContext()
        var error: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else {
            return .unavailable(reason: Self.sanitizedUnavailableReason(for: error))
        }

        do {
            let success = try await context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason)
            return success ? .authenticated : .failed
        } catch let laError as LAError {
            return Self.mapEvaluateError(laError.code)
        } catch {
            return .failed
        }
    }

    private static func mapEvaluateError(_ code: LAError.Code) -> BiometricAuthResult {
        switch code {
        case .userCancel, .appCancel, .systemCancel, .userFallback:
            .cancelled
        case .passcodeNotSet:
            .unavailable(reason: passcodeUnavailableMessage)
        case .biometryNotAvailable, .biometryNotEnrolled:
            .unavailable(reason: passcodeUnavailableMessage)
        case .biometryLockout:
            .unavailable(reason: lockoutMessage)
        default:
            .failed
        }
    }

    private static func sanitizedUnavailableReason(for error: NSError?) -> String {
        guard let error, error.domain == LAErrorDomain, let code = LAError.Code(rawValue: error.code) else {
            return genericUnavailableMessage
        }
        switch code {
        case .passcodeNotSet, .biometryNotAvailable, .biometryNotEnrolled:
            return passcodeUnavailableMessage
        case .biometryLockout:
            return lockoutMessage
        default:
            return genericUnavailableMessage
        }
    }
}
#endif
