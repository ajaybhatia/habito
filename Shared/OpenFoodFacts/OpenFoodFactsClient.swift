import Foundation

nonisolated protocol HTTPDataFetcher: Sendable {
    func fetch(request: URLRequest) async throws -> (Data, URLResponse)
}

nonisolated struct URLSessionHTTPDataFetcher: HTTPDataFetcher, Sendable {
    static let defaultTimeout: TimeInterval = 15

    private let session: URLSession
    private let allowedHost: String
    private let maxResponseBytes: Int
    private let timeoutInterval: TimeInterval

    init(
        session: URLSession = .shared,
        allowedHost: String = OpenFoodFactsClient.allowedHost,
        maxResponseBytes: Int = OpenFoodFactsClient.defaultMaxResponseBytes,
        timeoutInterval: TimeInterval = URLSessionHTTPDataFetcher.defaultTimeout
    ) {
        self.session = session
        self.allowedHost = allowedHost.lowercased()
        self.maxResponseBytes = maxResponseBytes
        self.timeoutInterval = timeoutInterval
    }

    func fetch(request: URLRequest) async throws -> (Data, URLResponse) {
        guard let url = request.url,
              url.scheme?.lowercased() == "https",
              url.host?.lowercased() == allowedHost
        else {
            throw OFFError.invalidResponse
        }

        var configured = request
        configured.timeoutInterval = timeoutInterval
        if configured.value(forHTTPHeaderField: "User-Agent") == nil {
            configured.setValue(OpenFoodFactsClient.userAgent, forHTTPHeaderField: "User-Agent")
        }

        do {
            let (bytes, response) = try await session.bytes(for: configured)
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
        } catch is URLError {
            throw OFFError.networkUnavailable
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

    private let fetcher: any HTTPDataFetcher
    private let cache: OFFCacheStore
    private let maxResponseBytes: Int
    private let timeoutInterval: TimeInterval
    private let decoder = JSONDecoder()

    init(
        fetcher: any HTTPDataFetcher = URLSessionHTTPDataFetcher(),
        cache: OFFCacheStore = OFFCacheStore(),
        maxResponseBytes: Int = OpenFoodFactsClient.defaultMaxResponseBytes,
        timeoutInterval: TimeInterval = OpenFoodFactsClient.defaultTimeout
    ) {
        self.fetcher = fetcher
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
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 2 else {
            return []
        }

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

        let products = envelope.products.compactMap { raw -> OFFProduct? in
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
        } catch is URLError {
            throw OFFError.networkUnavailable
        } catch {
            throw OFFError.networkUnavailable
        }

        guard let http = response as? HTTPURLResponse else {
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
              rawKcal >= 0
        else {
            throw OFFError.missingEnergy
        }

        let name = [raw.productName, raw.productNameEn]
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .first { !$0.isEmpty }
        guard let name else {
            throw OFFError.invalidResponse
        }

        let barcode = raw.code?.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedBarcode = (barcode?.isEmpty == false) ? barcode! : fallbackBarcode
        let brand = raw.brands?.trimmingCharacters(in: .whitespacesAndNewlines)
        let servingSize = raw.servingSize?.trimmingCharacters(in: .whitespacesAndNewlines)
        let quantity = raw.quantity?.trimmingCharacters(in: .whitespacesAndNewlines)

        return OFFProduct(
            barcode: resolvedBarcode,
            name: name,
            brand: (brand?.isEmpty == false) ? brand : nil,
            kcalPer100g: rawKcal,
            proteinPer100g: sanitizedMacro(raw.nutriments?.proteins100g) ?? 0,
            carbsPer100g: sanitizedMacro(raw.nutriments?.carbohydrates100g) ?? 0,
            fatPer100g: sanitizedMacro(raw.nutriments?.fat100g) ?? 0,
            fiberPer100g: sanitizedMacro(raw.nutriments?.fiber100g),
            servingSize: (servingSize?.isEmpty == false) ? servingSize : nil,
            quantity: (quantity?.isEmpty == false) ? quantity : nil,
            attribution: OFFProduct.defaultAttribution
        )
    }

    private static func sanitizedMacro(_ value: Double?) -> Double? {
        guard let value, value.isFinite, value >= 0 else { return nil }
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
