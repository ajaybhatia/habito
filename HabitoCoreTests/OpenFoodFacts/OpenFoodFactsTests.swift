import Foundation
import Testing

private final class FakeClock: Clock, @unchecked Sendable {
    private let lock = NSLock()
    private var current: Date

    init(_ start: Date = Date(timeIntervalSince1970: 1_766_000_000)) {
        self.current = start
    }

    func now() -> Date {
        lock.withLock { current }
    }

    func advance(by seconds: TimeInterval) {
        lock.withLock {
            current = current.addingTimeInterval(seconds)
        }
    }
}

private final class MockHTTPDataFetcher: HTTPDataFetcher, @unchecked Sendable {
    private let lock = NSLock()
    private var responses: [Result<(Data, URLResponse), any Error>] = []
    private(set) var recordedRequests: [URLRequest] = []

    var callCount: Int {
        lock.withLock { recordedRequests.count }
    }

    func enqueue(json: String, statusCode: Int = 200, url: URL? = nil) {
        enqueue(data: Data(json.utf8), statusCode: statusCode, url: url)
    }

    func enqueue(data: Data, statusCode: Int = 200, url: URL? = nil) {
        let responseURL = url ?? URL(string: "https://world.openfoodfacts.org/api/v2/product/test.json")!
        let response = HTTPURLResponse(
            url: responseURL,
            statusCode: statusCode,
            httpVersion: "HTTP/1.1",
            headerFields: nil
        )!
        lock.withLock {
            responses.append(.success((data, response)))
        }
    }

    func enqueue(error: any Error) {
        lock.withLock {
            responses.append(.failure(error))
        }
    }

    func fetch(request: URLRequest) async throws -> (Data, URLResponse) {
        let next: Result<(Data, URLResponse), any Error> = lock.withLock {
            recordedRequests.append(request)
            guard !responses.isEmpty else {
                return .failure(OFFError.networkUnavailable)
            }
            return responses.removeFirst()
        }
        return try next.get()
    }
}

private func makeTempCacheURL() -> URL {
    FileManager.default.temporaryDirectory
        .appendingPathComponent("habito-off-tests-\(UUID().uuidString)", isDirectory: true)
        .appendingPathComponent("cache.json", isDirectory: false)
}

private let validBarcodeFixture = """
{
  "status": 1,
  "product": {
    "code": "8901058851298",
    "product_name": "Whole Wheat Atta",
    "brands": "Aashirvaad",
    "serving_size": "30 g",
    "quantity": "5 kg",
    "nutriments": {
      "energy-kcal_100g": 340,
      "proteins_100g": 11.8,
      "carbohydrates_100g": 69.5,
      "fat_100g": 1.7,
      "fiber_100g": 10.7
    }
  }
}
"""

private let missingEnergyFixture = """
{
  "status": 1,
  "product": {
    "code": "8901058851298",
    "product_name": "Mystery Snack",
    "nutriments": {
      "proteins_100g": 5.0
    }
  }
}
"""

private let searchFixture = """
{
  "products": [
    {
      "code": "12345678",
      "product_name": "Rolled Oats",
      "brands": "Quaker",
      "serving_size": "40 g",
      "nutriments": {
        "energy-kcal_100g": 389,
        "proteins_100g": 16.9,
        "carbohydrates_100g": 66.3,
        "fat_100g": 6.9,
        "fiber_100g": 10.6
      }
    },
    {
      "code": "87654321",
      "product_name": "Incomplete Oats",
      "nutriments": {
        "proteins_100g": 10.0
      }
    },
    {
      "code": "11223344",
      "product_name_en": "Steel Cut Oats",
      "nutriments": {
        "energy-kcal_100g": 379,
        "proteins_100g": 13.0,
        "carbohydrates_100g": 68.0,
        "fat_100g": 6.5
      }
    }
  ]
}
"""

@Suite("OpenFoodFactsTests")
struct OpenFoodFactsTests {
    @Test("Rejects invalid barcodes and accepts EAN-8, UPC-A, EAN-13 and GTIN-14")
    func barcodeValidation() async {
        let cacheURL = makeTempCacheURL()
        defer { try? FileManager.default.removeItem(at: cacheURL.deletingLastPathComponent()) }
        let fetcher = MockHTTPDataFetcher()
        let client = OpenFoodFactsClient(fetcher: fetcher, cache: OFFCacheStore(fileURL: cacheURL))

        let invalid = ["", "   ", "1234567", "123456789012345", "12345abc", "1234 5678", "8901-0588"]
        for code in invalid {
            await #expect(throws: OFFError.invalidBarcode) {
                _ = try await client.lookupBarcode(code)
            }
        }
        #expect(fetcher.callCount == 0)

        let valid = ["12345678", "012345678905", "8901058851298", "00012345678905"]
        for code in valid {
            #expect(OpenFoodFactsClient.isValidBarcode(code))
        }
    }

    @Test("Decodes valid barcode fixture with attribution and expected request headers")
    func validBarcodeLookup() async throws {
        let cacheURL = makeTempCacheURL()
        defer { try? FileManager.default.removeItem(at: cacheURL.deletingLastPathComponent()) }
        let fetcher = MockHTTPDataFetcher()
        fetcher.enqueue(json: validBarcodeFixture)
        let client = OpenFoodFactsClient(fetcher: fetcher, cache: OFFCacheStore(fileURL: cacheURL))

        let product = try await client.lookupBarcode("8901058851298")

        #expect(product.barcode == "8901058851298")
        #expect(product.name == "Whole Wheat Atta")
        #expect(product.brand == "Aashirvaad")
        #expect(product.kcalPer100g == 340)
        #expect(product.proteinPer100g == 11.8)
        #expect(product.carbsPer100g == 69.5)
        #expect(product.fatPer100g == 1.7)
        #expect(product.fiberPer100g == 10.7)
        #expect(product.servingSize == "30 g")
        #expect(product.quantity == "5 kg")
        #expect(product.attribution == "Open Food Facts (ODbL)")

        let request = try #require(fetcher.recordedRequests.first)
        let requestURL = try #require(request.url)
        let components = try #require(URLComponents(url: requestURL, resolvingAgainstBaseURL: false))
        #expect(components.scheme == "https")
        #expect(components.host == "world.openfoodfacts.org")
        #expect(components.path == "/api/v2/product/8901058851298.json")
        #expect(components.queryItems?.first { $0.name == "fields" }?.value == OpenFoodFactsClient.requestedFields)
        #expect(request.value(forHTTPHeaderField: "User-Agent") == "Habito/1.0 (iOS)")
    }

    @Test("Maps missing product, missing energy, server error, offline and invalid JSON")
    func errorMapping() async {
        let cacheURL = makeTempCacheURL()
        defer { try? FileManager.default.removeItem(at: cacheURL.deletingLastPathComponent()) }
        let cache = OFFCacheStore(fileURL: cacheURL)
        let fetcher = MockHTTPDataFetcher()
        let client = OpenFoodFactsClient(fetcher: fetcher, cache: cache)

        fetcher.enqueue(json: "{\"status\": 0}")
        await #expect(throws: OFFError.notFound) {
            _ = try await client.lookupBarcode("12345678")
        }

        fetcher.enqueue(json: "{}", statusCode: 404)
        await #expect(throws: OFFError.notFound) {
            _ = try await client.lookupBarcode("12345678")
        }

        fetcher.enqueue(json: missingEnergyFixture)
        await #expect(throws: OFFError.missingEnergy) {
            _ = try await client.lookupBarcode("8901058851298")
        }

        fetcher.enqueue(json: "server error", statusCode: 500)
        await #expect(throws: OFFError.serverError(500)) {
            _ = try await client.lookupBarcode("12345678")
        }

        fetcher.enqueue(error: URLError(.notConnectedToInternet))
        await #expect(throws: OFFError.networkUnavailable) {
            _ = try await client.lookupBarcode("12345678")
        }

        fetcher.enqueue(json: "{not valid json")
        await #expect(throws: OFFError.invalidResponse) {
            _ = try await client.lookupBarcode("12345678")
        }
    }

    @Test("Parses search fixture, builds query URL and filters products missing energy")
    func searchProductsAndFiltering() async throws {
        let cacheURL = makeTempCacheURL()
        defer { try? FileManager.default.removeItem(at: cacheURL.deletingLastPathComponent()) }
        let fetcher = MockHTTPDataFetcher()
        fetcher.enqueue(json: searchFixture)
        let client = OpenFoodFactsClient(fetcher: fetcher, cache: OFFCacheStore(fileURL: cacheURL))

        #expect(try await client.searchProducts(query: "   ").isEmpty)
        #expect(try await client.searchProducts(query: "o").isEmpty)
        #expect(fetcher.callCount == 0)

        let results = try await client.searchProducts(query: "  oats  ")
        #expect(results.count == 2)
        #expect(results.map(\.name) == ["Rolled Oats", "Steel Cut Oats"])
        #expect(results.allSatisfy { $0.attribution == "Open Food Facts (ODbL)" })

        let request = try #require(fetcher.recordedRequests.first)
        let requestURL = try #require(request.url)
        let components = try #require(URLComponents(url: requestURL, resolvingAgainstBaseURL: false))
        #expect(components.path == "/cgi/search.pl")
        #expect(components.queryItems?.first { $0.name == "search_terms" }?.value == "oats")
        #expect(components.queryItems?.first { $0.name == "json" }?.value == "1")
        #expect(components.queryItems?.first { $0.name == "page_size" }?.value == "20")
        #expect(components.queryItems?.first { $0.name == "fields" }?.value == OpenFoodFactsClient.requestedFields)
    }

    @Test("Caches barcode results for 30 days and falls back to network after expiry")
    func thirtyDayCacheTTLAndFallback() async throws {
        let cacheURL = makeTempCacheURL()
        defer { try? FileManager.default.removeItem(at: cacheURL.deletingLastPathComponent()) }
        let clock = FakeClock()
        let cache = OFFCacheStore(fileURL: cacheURL, clock: clock)
        let fetcher = MockHTTPDataFetcher()
        fetcher.enqueue(json: validBarcodeFixture)
        fetcher.enqueue(json: validBarcodeFixture.replacingOccurrences(of: "340", with: "355"))
        let client = OpenFoodFactsClient(fetcher: fetcher, cache: cache)

        let first = try await client.lookupBarcode("8901058851298")
        #expect(first.kcalPer100g == 340)
        #expect(fetcher.callCount == 1)

        clock.advance(by: 30 * 24 * 60 * 60 - 1)
        let cached = try await client.lookupBarcode("8901058851298")
        #expect(cached.kcalPer100g == 340)
        #expect(fetcher.callCount == 1)

        clock.advance(by: 2)
        let refreshed = try await client.lookupBarcode("8901058851298")
        #expect(refreshed.kcalPer100g == 355)
        #expect(fetcher.callCount == 2)
    }

    @Test("Evicts oldest entries when cache exceeds max entry count and persists to disk")
    func cacheMaxEntryEviction() async {
        let cacheURL = makeTempCacheURL()
        defer { try? FileManager.default.removeItem(at: cacheURL.deletingLastPathComponent()) }
        let clock = FakeClock()
        let cache = OFFCacheStore(fileURL: cacheURL, maxEntries: 3, clock: clock)

        for index in 1...4 {
            let code = String(format: "1000000%d", index)
            let product = OFFProduct(
                barcode: code,
                name: "Product \(index)",
                kcalPer100g: Double(index * 100),
                proteinPer100g: 1,
                carbsPer100g: 2,
                fatPer100g: 3
            )
            await cache.setProduct(product, forBarcode: code)
            clock.advance(by: 10)
        }

        #expect(await cache.entryCount() == 3)
        #expect(await cache.product(forBarcode: "10000001") == nil)
        #expect(await cache.product(forBarcode: "10000004") != nil)

        let reloaded = OFFCacheStore(fileURL: cacheURL, maxEntries: 3, clock: clock)
        #expect(await reloaded.entryCount() == 3)
        #expect(await reloaded.product(forBarcode: "10000001") == nil)
        #expect(await reloaded.product(forBarcode: "10000002")?.name == "Product 2")
        #expect(await reloaded.product(forBarcode: "10000004")?.name == "Product 4")
    }

    @Test("Enforces response size cap")
    func responseSizeCap() async {
        let cacheURL = makeTempCacheURL()
        defer { try? FileManager.default.removeItem(at: cacheURL.deletingLastPathComponent()) }
        let fetcher = MockHTTPDataFetcher()
        let oversized = Data(repeating: 0x7B, count: OpenFoodFactsClient.defaultMaxResponseBytes + 1)
        fetcher.enqueue(data: oversized)
        let client = OpenFoodFactsClient(fetcher: fetcher, cache: OFFCacheStore(fileURL: cacheURL))

        await #expect(throws: OFFError.invalidResponse) {
            _ = try await client.lookupBarcode("8901058851298")
        }
    }

    @Test("URLSessionHTTPDataFetcher rejects non-HTTPS and unexpected hosts")
    func fetcherHostAndSchemeEnforcement() async {
        let fetcher = URLSessionHTTPDataFetcher()
        let httpRequest = URLRequest(url: URL(string: "http://world.openfoodfacts.org/api/v2/product/12345678.json")!)
        let wrongHostRequest = URLRequest(url: URL(string: "https://example.com/api/v2/product/12345678.json")!)

        await #expect(throws: OFFError.invalidResponse) {
            _ = try await fetcher.fetch(request: httpRequest)
        }
        await #expect(throws: OFFError.invalidResponse) {
            _ = try await fetcher.fetch(request: wrongHostRequest)
        }
    }

    @Test("Rejects non-ASCII digits and trims whitespace around barcodes")
    func barcodeValidationEdgeCases() async throws {
        let cacheURL = makeTempCacheURL()
        defer { try? FileManager.default.removeItem(at: cacheURL.deletingLastPathComponent()) }
        let fetcher = MockHTTPDataFetcher()
        fetcher.enqueue(json: validBarcodeFixture)
        let client = OpenFoodFactsClient(fetcher: fetcher, cache: OFFCacheStore(fileURL: cacheURL))

        let nonASCIIDigits = ["１２３４５６７８", "١٢٣٤٥٦٧٨", "1234567８"]
        for code in nonASCIIDigits {
            await #expect(throws: OFFError.invalidBarcode) {
                _ = try await client.lookupBarcode(code)
            }
        }
        #expect(fetcher.callCount == 0)

        let product = try await client.lookupBarcode("  8901058851298  ")
        #expect(product.barcode == "8901058851298")
        #expect(fetcher.callCount == 1)
    }

    @Test("Corrupted or truncated cache file falls back to empty and remains usable")
    func corruptedCacheFileFallback() async throws {
        let cacheURL = makeTempCacheURL()
        defer { try? FileManager.default.removeItem(at: cacheURL.deletingLastPathComponent()) }
        let directory = cacheURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Data("{not json".utf8).write(to: cacheURL)

        let cache = OFFCacheStore(fileURL: cacheURL)
        #expect(await cache.product(forBarcode: "8901058851298") == nil)
        #expect(await cache.entryCount() == 0)

        let product = OFFProduct(
            barcode: "8901058851298",
            name: "Recovered",
            kcalPer100g: 100,
            proteinPer100g: 1,
            carbsPer100g: 2,
            fatPer100g: 3
        )
        await cache.setProduct(product, forBarcode: "8901058851298")
        #expect(await cache.product(forBarcode: "8901058851298")?.name == "Recovered")

        let reloaded = OFFCacheStore(fileURL: cacheURL)
        #expect(await reloaded.product(forBarcode: "8901058851298")?.name == "Recovered")
    }

    @Test("Treats exact 30-day boundary as expired")
    func exactTTLBoundaryExpiresEntry() async {
        let cacheURL = makeTempCacheURL()
        defer { try? FileManager.default.removeItem(at: cacheURL.deletingLastPathComponent()) }
        let clock = FakeClock()
        let cache = OFFCacheStore(fileURL: cacheURL, clock: clock)
        let product = OFFProduct(
            barcode: "12345678",
            name: "Boundary",
            kcalPer100g: 100,
            proteinPer100g: 1,
            carbsPer100g: 2,
            fatPer100g: 3
        )

        await cache.setProduct(product, forBarcode: "12345678")
        clock.advance(by: 30 * 24 * 60 * 60)
        #expect(await cache.product(forBarcode: "12345678") == nil)
    }

    @Test("Rejects invalid kcal values and sanitizes invalid macro values")
    func invalidNutrimentValues() async throws {
        let cacheURL = makeTempCacheURL()
        defer { try? FileManager.default.removeItem(at: cacheURL.deletingLastPathComponent()) }
        let fetcher = MockHTTPDataFetcher()
        let client = OpenFoodFactsClient(fetcher: fetcher, cache: OFFCacheStore(fileURL: cacheURL))

        // Negative kcal is present but invalid -> missingEnergy (no usable energy).
        fetcher.enqueue(json: """
        {
          "status": 1,
          "product": {
            "code": "12345678",
            "product_name": "Bad Kcal",
            "nutriments": { "energy-kcal_100g": -1, "proteins_100g": 1 }
          }
        }
        """)
        await #expect(throws: OFFError.missingEnergy) {
            _ = try await client.lookupBarcode("12345678")
        }

        // Non-numeric nutriment values make the payload unreadable.
        fetcher.enqueue(json: """
        {
          "status": 1,
          "product": {
            "code": "12345678",
            "product_name": "Bad Type",
            "nutriments": { "energy-kcal_100g": "lots" }
          }
        }
        """)
        await #expect(throws: OFFError.invalidResponse) {
            _ = try await client.lookupBarcode("12345678")
        }

        // Negative macros are sanitized; missing macros default to 0/nil.
        fetcher.enqueue(json: """
        {
          "status": 1,
          "product": {
            "code": "12345678",
            "product_name": "Weird Macros",
            "nutriments": {
              "energy-kcal_100g": 100,
              "proteins_100g": -5,
              "carbohydrates_100g": -0.1,
              "fiber_100g": -1
            }
          }
        }
        """)
        let product = try await client.lookupBarcode("12345678")
        #expect(product.kcalPer100g == 100)
        #expect(product.proteinPer100g == 0)
        #expect(product.carbsPer100g == 0)
        #expect(product.fatPer100g == 0)
        #expect(product.fiberPer100g == nil)
    }

    @Test("Caches search results by normalized query and expires them")
    func searchCacheNormalizationAndExpiry() async throws {
        let cacheURL = makeTempCacheURL()
        defer { try? FileManager.default.removeItem(at: cacheURL.deletingLastPathComponent()) }
        let clock = FakeClock()
        let cache = OFFCacheStore(fileURL: cacheURL, clock: clock)
        let fetcher = MockHTTPDataFetcher()
        fetcher.enqueue(json: searchFixture)
        fetcher.enqueue(json: searchFixture)
        let client = OpenFoodFactsClient(fetcher: fetcher, cache: cache)

        let first = try await client.searchProducts(query: "  Oats  ")
        #expect(first.count == 2)
        #expect(fetcher.callCount == 1)

        let cached = try await client.searchProducts(query: "OATS")
        #expect(cached.map(\.name) == first.map(\.name))
        #expect(fetcher.callCount == 1)

        clock.advance(by: 30 * 24 * 60 * 60)
        let refreshed = try await client.searchProducts(query: "oats")
        #expect(refreshed.count == 2)
        #expect(fetcher.callCount == 2)
    }

    @Test("Handles concurrent cache reads and writes without corruption")
    func concurrentCacheAccess() async {
        let cacheURL = makeTempCacheURL()
        defer { try? FileManager.default.removeItem(at: cacheURL.deletingLastPathComponent()) }
        let cache = OFFCacheStore(fileURL: cacheURL, maxEntries: 200)

        await withTaskGroup(of: Void.self) { group in
            for index in 0..<40 {
                group.addTask {
                    let code = String(format: "200000%02d", index)
                    let product = OFFProduct(
                        barcode: code,
                        name: "Concurrent \(index)",
                        kcalPer100g: Double(index),
                        proteinPer100g: 1,
                        carbsPer100g: 1,
                        fatPer100g: 1
                    )
                    await cache.setProduct(product, forBarcode: code)
                    _ = await cache.product(forBarcode: code)
                    await cache.setProducts([product], forQuery: "q\(index)")
                    _ = await cache.products(forQuery: "q\(index)")
                }
            }
        }

        let count = await cache.entryCount()
        #expect(count > 0)
        #expect(count <= 200)
        let sample = await cache.product(forBarcode: "20000039")
        #expect(sample?.name == "Concurrent 39")
    }

    @Test("Treats blank/whitespace search query as empty and does not cache")
    func blankSearchQuery() async throws {
        let cacheURL = makeTempCacheURL()
        defer { try? FileManager.default.removeItem(at: cacheURL.deletingLastPathComponent()) }
        let fetcher = MockHTTPDataFetcher()
        let client = OpenFoodFactsClient(fetcher: fetcher, cache: OFFCacheStore(fileURL: cacheURL))

        #expect(try await client.searchProducts(query: "").isEmpty)
        #expect(try await client.searchProducts(query: "   \n\t  ").isEmpty)
        #expect(fetcher.callCount == 0)
    }

    @Test("Propagates CancellationError and URLError.cancelled unchanged")
    func cancellationPropagation() async {
        let cacheURL = makeTempCacheURL()
        defer { try? FileManager.default.removeItem(at: cacheURL.deletingLastPathComponent()) }
        let fetcher = MockHTTPDataFetcher()
        let client = OpenFoodFactsClient(fetcher: fetcher, cache: OFFCacheStore(fileURL: cacheURL))

        fetcher.enqueue(error: CancellationError())
        await #expect(throws: CancellationError.self) {
            _ = try await client.lookupBarcode("12345678")
        }

        fetcher.enqueue(error: URLError(.cancelled))
        await #expect {
            _ = try await client.lookupBarcode("12345678")
        } throws: { error in
            guard let urlError = error as? URLError else { return false }
            return urlError.code == .cancelled
        }
    }

    @Test("URL validation rejects HTTP downgrade, wrong host, non-443 port and userinfo URLs")
    func urlValidationAllowlist() {
        #expect(URLSessionHTTPDataFetcher.isAllowedURL(URL(string: "https://world.openfoodfacts.org/api/v2/product/12345678.json")!))
        #expect(URLSessionHTTPDataFetcher.isAllowedURL(URL(string: "https://world.openfoodfacts.org:443/api/v2/product/12345678.json")!))
        #expect(URLSessionHTTPDataFetcher.isAllowedURL(URL(string: "https://WORLD.OPENFOODFACTS.ORG/api/v2/product/12345678.json")!))

        let rejected = [
            "http://world.openfoodfacts.org/api/v2/product/12345678.json",
            "https://example.com/api/v2/product/12345678.json",
            "https://world.openfoodfacts.org.evil.com/api/v2/product/12345678.json",
            "https://world.openfoodfacts.org:8443/api/v2/product/12345678.json",
            "https://world.openfoodfacts.org:80/api/v2/product/12345678.json",
            "https://user:pass@world.openfoodfacts.org/api/v2/product/12345678.json",
            "https://user@world.openfoodfacts.org/api/v2/product/12345678.json",
            "ftp://world.openfoodfacts.org/api/v2/product/12345678.json"
        ]
        for raw in rejected {
            #expect(!URLSessionHTTPDataFetcher.isAllowedURL(URL(string: raw)!))
        }
    }

    @Test("Rejects HTTP response whose final URL fails host or scheme allowlist")
    func responseURLMismatchRejected() async {
        let cacheURL = makeTempCacheURL()
        defer { try? FileManager.default.removeItem(at: cacheURL.deletingLastPathComponent()) }
        let fetcher = MockHTTPDataFetcher()
        let client = OpenFoodFactsClient(fetcher: fetcher, cache: OFFCacheStore(fileURL: cacheURL))

        fetcher.enqueue(
            json: validBarcodeFixture,
            url: URL(string: "https://evil.example.com/api/v2/product/8901058851298.json")!
        )
        await #expect(throws: OFFError.invalidResponse) {
            _ = try await client.lookupBarcode("8901058851298")
        }

        fetcher.enqueue(
            json: validBarcodeFixture,
            url: URL(string: "http://world.openfoodfacts.org/api/v2/product/8901058851298.json")!
        )
        await #expect(throws: OFFError.invalidResponse) {
            _ = try await client.lookupBarcode("8901058851298")
        }
    }

    @Test("Enforces upper bounds on nutriments and caps decoded string field lengths")
    func nutrimentUpperBoundsAndFieldCaps() async throws {
        let cacheURL = makeTempCacheURL()
        defer { try? FileManager.default.removeItem(at: cacheURL.deletingLastPathComponent()) }
        let fetcher = MockHTTPDataFetcher()
        let client = OpenFoodFactsClient(fetcher: fetcher, cache: OFFCacheStore(fileURL: cacheURL))

        fetcher.enqueue(json: """
        {
          "status": 1,
          "product": {
            "code": "12345678",
            "product_name": "Extreme Kcal",
            "nutriments": { "energy-kcal_100g": 1e300 }
          }
        }
        """)
        await #expect(throws: OFFError.missingEnergy) {
            _ = try await client.lookupBarcode("12345678")
        }

        let longName = String(repeating: "A", count: 400)
        let longBrand = String(repeating: "B", count: 350)
        fetcher.enqueue(json: """
        {
          "status": 1,
          "product": {
            "code": "12345678",
            "product_name": "\(longName)",
            "brands": "\(longBrand)",
            "nutriments": {
              "energy-kcal_100g": 250,
              "proteins_100g": 150,
              "carbohydrates_100g": 100.1,
              "fat_100g": 100,
              "fiber_100g": 999
            }
          }
        }
        """)
        let product = try await client.lookupBarcode("12345678")
        #expect(product.proteinPer100g == 0)
        #expect(product.carbsPer100g == 0)
        #expect(product.fatPer100g == 100)
        #expect(product.fiberPer100g == nil)
        #expect(product.name.count == OpenFoodFactsClient.maxFieldLength)
        #expect(product.brand?.count == OpenFoodFactsClient.maxFieldLength)
    }

    @Test("Caps search query length to 200 characters and search results to 20")
    func searchQueryAndResultCaps() async throws {
        let cacheURL = makeTempCacheURL()
        defer { try? FileManager.default.removeItem(at: cacheURL.deletingLastPathComponent()) }
        let fetcher = MockHTTPDataFetcher()
        let items = (1...25).map { index in
            """
            {
              "code": "\(String(format: "100000%02d", index))",
              "product_name": "Item \(index)",
              "nutriments": { "energy-kcal_100g": \(index * 10) }
            }
            """
        }.joined(separator: ",")
        fetcher.enqueue(json: "{\"products\": [\(items)]}")
        let client = OpenFoodFactsClient(fetcher: fetcher, cache: OFFCacheStore(fileURL: cacheURL))

        let longQuery = String(repeating: "x", count: 260)
        let results = try await client.searchProducts(query: longQuery)
        #expect(results.count == OpenFoodFactsClient.maxSearchResults)

        let request = try #require(fetcher.recordedRequests.first)
        let requestURL = try #require(request.url)
        let components = try #require(URLComponents(url: requestURL, resolvingAgainstBaseURL: false))
        let sentQuery = components.queryItems?.first { $0.name == "search_terms" }?.value
        #expect(sentQuery?.count == OpenFoodFactsClient.maxSearchQueryLength)
    }
}
