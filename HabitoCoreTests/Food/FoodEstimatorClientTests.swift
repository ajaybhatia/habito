import Foundation
import Testing

private actor RequestCapture {
    var url: URL?
    var auth: String?
    var apiKey: String?
    var body: [String: String]?

    func record(_ request: URLRequest) {
        url = request.url
        auth = request.value(forHTTPHeaderField: "Authorization")
        apiKey = request.value(forHTTPHeaderField: "apikey")
        if let httpBody = request.httpBody {
            body = try? JSONDecoder().decode([String: String].self, from: httpBody)
        }
    }
}

nonisolated struct FoodEstimatorClientTests {
    private let env = AppEnvironment(
        appGroupID: "group.test.habito",
        supabaseHost: "example.supabase.co",
        supabaseAnonKey: "test-anon-key"
    )

    private func response(url: URL, status: Int) -> HTTPURLResponse {
        HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil)!
    }

    @Test func sendsAuthenticatedRequestAndDecodesValidEstimate() async throws {
        let capture = RequestCapture()
        let payload = """
        {
          "name": "Veg Dalia",
          "servingName": "1 bowl",
          "servingGrams": 250,
          "kcal": 238,
          "protein": 7.3,
          "carbs": 41.3,
          "fat": 4.5,
          "fiber": 7.5,
          "note": "Home-style with mixed vegetables"
        }
        """.data(using: .utf8)!

        let client = FoodEstimatorClient(environment: env) { request in
            await capture.record(request)
            return (payload, self.response(url: request.url!, status: 200))
        }

        let estimate = try await client.estimate(query: "  1 bowl veg dalia  ", accessToken: "tok-123")

        #expect(await capture.url?.absoluteString == "https://example.supabase.co/functions/v1/estimate-food")
        #expect(await capture.auth == "Bearer tok-123")
        #expect(await capture.apiKey == "test-anon-key")
        #expect(await capture.body == ["query": "1 bowl veg dalia"])
        #expect(estimate.name == "Veg Dalia")
        #expect(estimate.servingName == "1 bowl")
        #expect(estimate.servingGrams == 250)
        #expect(estimate.kcal == 238)
        #expect(estimate.note == "Home-style with mixed vegetables")
    }

    @Test func validatesConfigurationSessionAndQuery() async {
        let unconfigured = FoodEstimatorClient(
            environment: AppEnvironment(appGroupID: "group.test.habito", supabaseHost: nil, supabaseAnonKey: nil)
        ) { _ in
            Issue.record("Transport must not be called when unconfigured")
            throw FoodEstimateError.networkUnavailable
        }

        await #expect(throws: FoodEstimateError.notConfigured) {
            try await unconfigured.estimate(query: "veg dalia", accessToken: "tok")
        }

        let client = FoodEstimatorClient(environment: env) { _ in
            Issue.record("Transport must not be called for invalid inputs")
            throw FoodEstimateError.networkUnavailable
        }

        await #expect(throws: FoodEstimateError.notSignedIn) {
            try await client.estimate(query: "veg dalia", accessToken: nil)
        }
        await #expect(throws: FoodEstimateError.invalidQuery) {
            try await client.estimate(query: "a", accessToken: "tok")
        }
        await #expect(throws: FoodEstimateError.invalidQuery) {
            try await client.estimate(query: String(repeating: "x", count: 161), accessToken: "tok")
        }
        await #expect(throws: FoodEstimateError.invalidQuery) {
            try await client.estimate(query: "veg\ndalia", accessToken: "tok")
        }
    }

    @Test func mapsErrorStatusesAndRejectsOutOfRangePayloads() async {
        for (status, expected) in [
            (401, FoodEstimateError.notSignedIn),
            (429, FoodEstimateError.rateLimited),
            (503, FoodEstimateError.serviceUnavailable),
        ] {
            let client = FoodEstimatorClient(environment: env) { request in
                (Data(), self.response(url: request.url!, status: status))
            }
            await #expect(throws: expected) {
                try await client.estimate(query: "veg dalia", accessToken: "tok")
            }
        }

        let negativeJSON = """
        {
          "name": "Bad Food",
          "servingName": "1 bowl",
          "servingGrams": 100,
          "kcal": -10,
          "protein": 2,
          "carbs": 10,
          "fat": 1,
          "fiber": 1,
          "note": null
        }
        """.data(using: .utf8)!

        let badClient = FoodEstimatorClient(environment: env) { request in
            (negativeJSON, self.response(url: request.url!, status: 200))
        }
        await #expect(throws: FoodEstimateError.invalidResponse) {
            try await badClient.estimate(query: "veg dalia", accessToken: "tok")
        }
    }
}
