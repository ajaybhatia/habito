import Foundation

nonisolated protocol HTTPDataFetcher: Sendable {
    func fetch(request: URLRequest) async throws -> (Data, URLResponse)
}

private final class AllowedHostRedirectDelegate: NSObject, URLSessionTaskDelegate, Sendable {
    private let allowedHost: String

    init(allowedHost: String) {
        self.allowedHost = allowedHost.lowercased()
        super.init()
    }

    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping (URLRequest?) -> Void
    ) {
        if let url = request.url,
           URLSessionHTTPDataFetcher.isAllowedURL(url, allowedHost: allowedHost)
        {
            completionHandler(request)
        } else {
            completionHandler(nil)
        }
    }
}

nonisolated struct URLSessionHTTPDataFetcher: HTTPDataFetcher, Sendable {
    static let defaultTimeout: TimeInterval = 15

    private let session: URLSession
    private let allowedHost: String
    private let maxResponseBytes: Int
    private let timeoutInterval: TimeInterval

    init(
        session: URLSession? = nil,
        allowedHost: String = OpenFoodFactsClient.allowedHost,
        maxResponseBytes: Int = OpenFoodFactsClient.defaultMaxResponseBytes,
        timeoutInterval: TimeInterval = URLSessionHTTPDataFetcher.defaultTimeout
    ) {
        let normalizedHost = allowedHost.lowercased()
        self.allowedHost = normalizedHost
        self.session = session ?? Self.makeDefaultSession(allowedHost: normalizedHost)
        self.maxResponseBytes = maxResponseBytes
        self.timeoutInterval = timeoutInterval
    }

    static func isAllowedURL(_ url: URL, allowedHost: String = OpenFoodFactsClient.allowedHost) -> Bool {
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              components.scheme?.lowercased() == "https",
              components.host?.lowercased() == allowedHost.lowercased(),
              components.port == nil || components.port == 443,
              components.user == nil,
              components.password == nil
        else {
            return false
        }
        return true
    }

    private static func makeDefaultSession(allowedHost: String) -> URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieStorage = nil
        config.httpShouldSetCookies = false
        config.urlCache = nil
        let delegate = AllowedHostRedirectDelegate(allowedHost: allowedHost)
        return URLSession(configuration: config, delegate: delegate, delegateQueue: nil)
    }

    func fetch(request: URLRequest) async throws -> (Data, URLResponse) {
        guard let url = request.url,
              Self.isAllowedURL(url, allowedHost: allowedHost)
        else {
            throw OFFError.invalidResponse
        }

        var configured = request
        configured.timeoutInterval = timeoutInterval
        if configured.value(forHTTPHeaderField: "User-Agent") == nil {
            configured.setValue(OpenFoodFactsClient.userAgent, forHTTPHeaderField: "User-Agent")
        }

        let redirectDelegate = AllowedHostRedirectDelegate(allowedHost: allowedHost)

        do {
            let (bytes, response) = try await session.bytes(for: configured, delegate: redirectDelegate)
            guard let responseURL = response.url,
                  Self.isAllowedURL(responseURL, allowedHost: allowedHost)
            else {
                throw OFFError.invalidResponse
            }
            if let http = response as? HTTPURLResponse,
               let contentLength = http.value(forHTTPHeaderField: "Content-Length").flatMap(Int.init),
               contentLength > maxResponseBytes
            {
                throw OFFError.invalidResponse
            }

            var data = Data()
            data.reserveCapacity(min(maxResponseBytes, 64 * 1024))
            for try await byte in bytes {
                if data.count >= maxResponseBytes {
                    throw OFFError.invalidResponse
                }
                data.append(byte)
            }
            return (data, response)
        } catch let error as OFFError {
            throw error
        } catch is CancellationError {
            throw CancellationError()
        } catch let error as URLError where error.code == .cancelled {
            throw error
        } catch {
            throw OFFError.networkUnavailable
        }
    }
}

nonisolated struct OpenFoodFactsClient: Sendable {
    static let allowedHost = "world.openfoodfacts.org"
    static let userAgent = "Habito/1.0 (iOS)"
    static let requestedFields = "code,product_name,brands,serving_size,quantity,nutriments"
    static let defaultMaxResponseBytes = 2 * 1024 * 1024
    static let defaultTimeout: TimeInterval = 15
    static let maxSearchQueryLength = 200
    static let maxSearchResults = 20
    static let maxFieldLength = 300
    static let maxKcalPer100g: Double = 10_000
    static let maxMacroPer100g: Double = 100

    private let fetcher: any HTTPDataFetcher
    private let cache: OFFCacheStore
    private let maxResponseBytes: Int
    private let timeoutInterval: TimeInterval
    private let decoder = JSONDecoder()

    init(
        fetcher: (any HTTPDataFetcher)? = nil,
        cache: OFFCacheStore = .shared,
        maxResponseBytes: Int = OpenFoodFactsClient.defaultMaxResponseBytes,
        timeoutInterval: TimeInterval = OpenFoodFactsClient.defaultTimeout
    ) {
        self.fetcher = fetcher ?? URLSessionHTTPDataFetcher(
            maxResponseBytes: maxResponseBytes,
            timeoutInterval: timeoutInterval
        )
        self.cache = cache
        self.maxResponseBytes = maxResponseBytes
        self.timeoutInterval = timeoutInterval
    }

    func lookupBarcode(_ code: String) async throws -> OFFProduct {
        let normalized = code.trimmingCharacters(in: .whitespacesAndNewlines)
        guard Self.isValidBarcode(normalized) else {
            throw OFFError.invalidBarcode
        }

        if let cached = await cache.product(forBarcode: normalized) {
            return cached
        }

        var components = URLComponents()
        components.scheme = "https"
        components.host = Self.allowedHost
        components.path = "/api/v2/product/\(normalized).json"
        components.queryItems = [
            URLQueryItem(name: "fields", value: Self.requestedFields)
        ]

        guard let url = components.url else {
            throw OFFError.invalidBarcode
        }

        let data = try await performGET(url: url, treat404AsNotFound: true)
        let envelope: BarcodeEnvelope
        do {
            envelope = try decoder.decode(BarcodeEnvelope.self, from: data)
        } catch {
            throw OFFError.invalidResponse
        }

        guard envelope.status == 1, let rawProduct = envelope.product else {
            throw OFFError.notFound
        }

        let product = try Self.mapProduct(rawProduct, fallbackBarcode: normalized)
        await cache.setProduct(product, forBarcode: normalized)
        return product
    }

    func searchProducts(query: String) async throws -> [OFFProduct] {
        let rawTrimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard rawTrimmed.count >= 2 else {
            return []
        }
        let trimmed = String(rawTrimmed.prefix(Self.maxSearchQueryLength))

        if let cached = await cache.products(forQuery: trimmed) {
            return cached
        }

        var components = URLComponents()
        components.scheme = "https"
        components.host = Self.allowedHost
        components.path = "/cgi/search.pl"
        components.queryItems = [
            URLQueryItem(name: "search_terms", value: trimmed),
            URLQueryItem(name: "json", value: "1"),
            URLQueryItem(name: "page_size", value: "20"),
            URLQueryItem(name: "fields", value: Self.requestedFields)
        ]

        guard let url = components.url else {
            throw OFFError.invalidResponse
        }

        let data = try await performGET(url: url, treat404AsNotFound: false)
        let envelope: SearchEnvelope
        do {
            envelope = try decoder.decode(SearchEnvelope.self, from: data)
        } catch {
            throw OFFError.invalidResponse
        }

        let products = envelope.products.prefix(Self.maxSearchResults).compactMap { raw -> OFFProduct? in
            guard let barcode = raw.code?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !barcode.isEmpty
            else {
                return nil
            }
            return try? Self.mapProduct(raw, fallbackBarcode: barcode)
        }

        await cache.setProducts(products, forQuery: trimmed)
        return products
    }

    static func isValidBarcode(_ code: String) -> Bool {
        (8...14).contains(code.count) && code.allSatisfy { $0.isASCII && $0.isNumber }
    }

    private func performGET(url: URL, treat404AsNotFound: Bool) async throws -> Data {
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = timeoutInterval
        request.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("application/json", forHTTPHeaderField: "Accept")

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await fetcher.fetch(request: request)
        } catch let error as OFFError {
            throw error
        } catch is CancellationError {
            throw CancellationError()
        } catch let error as URLError where error.code == .cancelled {
            throw error
        } catch {
            throw OFFError.networkUnavailable
        }

        guard let http = response as? HTTPURLResponse,
              let responseURL = http.url,
              URLSessionHTTPDataFetcher.isAllowedURL(responseURL, allowedHost: Self.allowedHost)
        else {
            throw OFFError.invalidResponse
        }

        if treat404AsNotFound && http.statusCode == 404 {
            throw OFFError.notFound
        }

        guard (200...299).contains(http.statusCode) else {
            throw OFFError.serverError(http.statusCode)
        }

        guard data.count <= maxResponseBytes else {
            throw OFFError.invalidResponse
        }

        return data
    }

    private static func mapProduct(_ raw: RawProduct, fallbackBarcode: String) throws -> OFFProduct {
        guard let rawKcal = raw.nutriments?.energyKcal100g,
              rawKcal.isFinite,
              rawKcal >= 0,
              rawKcal <= maxKcalPer100g
        else {
            throw OFFError.missingEnergy
        }

        let name = [raw.productName, raw.productNameEn]
            .compactMap(cappedField)
            .first
        guard let name else {
            throw OFFError.invalidResponse
        }

        let resolvedBarcode = cappedField(raw.code) ?? String(fallbackBarcode.prefix(maxFieldLength))

        return OFFProduct(
            barcode: resolvedBarcode,
            name: name,
            brand: cappedField(raw.brands),
            kcalPer100g: rawKcal,
            proteinPer100g: sanitizedMacro(raw.nutriments?.proteins100g) ?? 0,
            carbsPer100g: sanitizedMacro(raw.nutriments?.carbohydrates100g) ?? 0,
            fatPer100g: sanitizedMacro(raw.nutriments?.fat100g) ?? 0,
            fiberPer100g: sanitizedMacro(raw.nutriments?.fiber100g),
            servingSize: cappedField(raw.servingSize),
            quantity: cappedField(raw.quantity),
            attribution: OFFProduct.defaultAttribution
        )
    }

    private static func cappedField(_ value: String?) -> String? {
        guard let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty
        else {
            return nil
        }
        return String(trimmed.prefix(maxFieldLength))
    }

    private static func sanitizedMacro(_ value: Double?) -> Double? {
        guard let value, value.isFinite, value >= 0, value <= maxMacroPer100g else { return nil }
        return value
    }
}

private nonisolated struct BarcodeEnvelope: Decodable, Sendable {
    let status: Int
    let product: RawProduct?
}

private nonisolated struct SearchEnvelope: Decodable, Sendable {
    let products: [RawProduct]
}

private nonisolated struct RawProduct: Decodable, Sendable {
    let code: String?
    let productName: String?
    let productNameEn: String?
    let brands: String?
    let servingSize: String?
    let quantity: String?
    let nutriments: RawNutriments?

    enum CodingKeys: String, CodingKey {
        case code
        case productName = "product_name"
        case productNameEn = "product_name_en"
        case brands
        case servingSize = "serving_size"
        case quantity
        case nutriments
    }
}

private nonisolated struct RawNutriments: Decodable, Sendable {
    let energyKcal100g: Double?
    let proteins100g: Double?
    let carbohydrates100g: Double?
    let fat100g: Double?
    let fiber100g: Double?

    enum CodingKeys: String, CodingKey {
        case energyKcal100g = "energy-kcal_100g"
        case proteins100g = "proteins_100g"
        case carbohydrates100g = "carbohydrates_100g"
        case fat100g = "fat_100g"
        case fiber100g = "fiber_100g"
    }
}
