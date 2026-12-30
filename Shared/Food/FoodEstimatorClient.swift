import Foundation

nonisolated struct FoodEstimate: Codable, Equatable, Sendable {
    let name: String
    let servingName: String
    let servingGrams: Double
    let kcal: Double
    let protein: Double
    let carbs: Double
    let fat: Double
    let fiber: Double
    let note: String?

    var isValid: Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !servingName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && servingGrams.isFinite && servingGrams >= 1 && servingGrams <= 5000
            && kcal.isFinite && kcal >= 0 && kcal <= 5000
            && protein.isFinite && protein >= 0 && protein <= 1000
            && carbs.isFinite && carbs >= 0 && carbs <= 1000
            && fat.isFinite && fat >= 0 && fat <= 1000
            && fiber.isFinite && fiber >= 0 && fiber <= 1000
    }
}

nonisolated enum FoodEstimateError: LocalizedError, Equatable, Sendable {
    case notConfigured
    case notSignedIn
    case invalidQuery
    case rateLimited
    case serviceUnavailable
    case invalidResponse
    case networkUnavailable

    var errorDescription: String? {
        switch self {
        case .notConfigured:
            "AI food estimation requires Supabase configuration."
        case .notSignedIn:
            "Sign in to estimate foods with AI."
        case .invalidQuery:
            "Enter 2 to 160 characters describing the food."
        case .rateLimited:
            "Too many AI requests. Please try again shortly."
        case .serviceUnavailable:
            "AI estimation is unavailable right now."
        case .invalidResponse:
            "Could not read the AI nutrition estimate."
        case .networkUnavailable:
            "Network unavailable. Check your connection and try again."
        }
    }
}

nonisolated struct FoodEstimatorClient: Sendable {
    typealias Transport = @Sendable (URLRequest) async throws -> (Data, HTTPURLResponse)

    static let minQueryLength = 2
    static let maxQueryLength = 160

    private let endpointURL: URL?
    private let anonKey: String?
    private let transport: Transport

    init(
        environment: AppEnvironment,
        transport: @escaping Transport = Self.defaultTransport
    ) {
        if environment.isCloudConfigured,
           let baseURL = environment.supabaseURL,
           let anonKey = environment.supabaseAnonKey
        {
            self.endpointURL = baseURL.appendingPathComponent("functions/v1/estimate-food")
            self.anonKey = anonKey
        } else {
            self.endpointURL = nil
            self.anonKey = nil
        }
        self.transport = transport
    }

    static let defaultTransport: Transport = { request in
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw FoodEstimateError.invalidResponse
        }
        return (data, http)
    }

    func estimate(query: String, accessToken: String?) async throws -> FoodEstimate {
        guard let endpointURL, let anonKey else {
            throw FoodEstimateError.notConfigured
        }
        guard let accessToken, !accessToken.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw FoodEstimateError.notSignedIn
        }

        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= Self.minQueryLength,
              trimmed.count <= Self.maxQueryLength,
              !trimmed.unicodeScalars.contains(where: { $0.value < 0x20 || $0.value == 0x7F })
        else {
            throw FoodEstimateError.invalidQuery
        }

        var request = URLRequest(url: endpointURL)
        request.httpMethod = "POST"
        request.timeoutInterval = 20
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue(anonKey, forHTTPHeaderField: "apikey")
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        request.httpBody = try JSONSerialization.data(withJSONObject: ["query": trimmed])

        let data: Data
        let response: HTTPURLResponse
        do {
            (data, response) = try await transport(request)
        } catch let error as FoodEstimateError {
            throw error
        } catch {
            throw FoodEstimateError.networkUnavailable
        }

        switch response.statusCode {
        case 200:
            guard let estimate = try? JSONDecoder().decode(FoodEstimate.self, from: data),
                  estimate.isValid
            else {
                throw FoodEstimateError.invalidResponse
            }
            return estimate
        case 400:
            throw FoodEstimateError.invalidQuery
        case 401, 403:
            throw FoodEstimateError.notSignedIn
        case 429:
            throw FoodEstimateError.rateLimited
        case 502, 503, 504:
            throw FoodEstimateError.serviceUnavailable
        default:
            throw FoodEstimateError.serviceUnavailable
        }
    }
}
