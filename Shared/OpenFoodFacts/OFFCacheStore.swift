import Foundation

actor OFFCacheStore {
    static let shared = OFFCacheStore()
    static let defaultTTL: TimeInterval = 30 * 24 * 60 * 60
    static let defaultMaxEntries = 500
    static let defaultFileName = "OpenFoodFactsCache.json"

    private struct Entry<Value: Codable & Sendable>: Codable, Sendable {
        let value: Value
        let storedAt: Date
    }

    private struct StoragePayload: Codable, Sendable {
        var productsByBarcode: [String: Entry<OFFProduct>] = [:]
        var searchesByQuery: [String: Entry<[OFFProduct]>] = [:]
    }

    private let fileURL: URL
    private let ttl: TimeInterval
    private let maxEntries: Int
    private let clock: any Clock
    private let fileManager: FileManager
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()

    private var payload: StoragePayload?

    init(
        fileURL: URL? = nil,
        ttl: TimeInterval = OFFCacheStore.defaultTTL,
        maxEntries: Int = OFFCacheStore.defaultMaxEntries,
        clock: any Clock = SystemClock(),
        fileManager: FileManager = .default
    ) {
        self.fileURL = fileURL ?? Self.defaultCacheURL(fileManager: fileManager)
        self.ttl = max(0, ttl)
        self.maxEntries = max(1, maxEntries)
        self.clock = clock
        self.fileManager = fileManager
    }

    static func defaultCacheURL(
        appGroupID: String = AppEnvironment.defaultAppGroupID,
        fileManager: FileManager = .default
    ) -> URL {
        let container = AppGroup.containerURL(for: appGroupID, fileManager: fileManager)
        return container
            .appendingPathComponent("Caches", isDirectory: true)
            .appendingPathComponent(defaultFileName, isDirectory: false)
    }

    func product(forBarcode barcode: String) -> OFFProduct? {
        var state = loadIfNeeded()
        guard let entry = state.productsByBarcode[barcode] else {
            return nil
        }
        if isExpired(entry.storedAt) {
            state.productsByBarcode.removeValue(forKey: barcode)
            save(state)
            return nil
        }
        return entry.value
    }

    func setProduct(_ product: OFFProduct, forBarcode barcode: String) {
        var state = loadIfNeeded()
        pruneExpired(&state)
        state.productsByBarcode[barcode] = Entry(value: product, storedAt: clock.now())
        evictOldestIfNeeded(&state)
        save(state)
    }

    func products(forQuery query: String) -> [OFFProduct]? {
        let key = normalizedQueryKey(query)
        var state = loadIfNeeded()
        guard let entry = state.searchesByQuery[key] else {
            return nil
        }
        if isExpired(entry.storedAt) {
            state.searchesByQuery.removeValue(forKey: key)
            save(state)
            return nil
        }
        return entry.value
    }

    func setProducts(_ products: [OFFProduct], forQuery query: String) {
        let key = normalizedQueryKey(query)
        var state = loadIfNeeded()
        pruneExpired(&state)
        state.searchesByQuery[key] = Entry(value: products, storedAt: clock.now())
        evictOldestIfNeeded(&state)
        save(state)
    }

    func entryCount() -> Int {
        let state = loadIfNeeded()
        return state.productsByBarcode.count + state.searchesByQuery.count
    }

    func removeAll() {
        payload = StoragePayload()
        try? fileManager.removeItem(at: fileURL)
    }

    private func normalizedQueryKey(_ query: String) -> String {
        query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    private func isExpired(_ storedAt: Date) -> Bool {
        clock.now().timeIntervalSince(storedAt) >= ttl
    }

    private func pruneExpired(_ state: inout StoragePayload) {
        let now = clock.now()
        state.productsByBarcode = state.productsByBarcode.filter {
            now.timeIntervalSince($0.value.storedAt) < ttl
        }
        state.searchesByQuery = state.searchesByQuery.filter {
            now.timeIntervalSince($0.value.storedAt) < ttl
        }
    }

    private func evictOldestIfNeeded(_ state: inout StoragePayload) {
        let total = state.productsByBarcode.count + state.searchesByQuery.count
        guard total > maxEntries else { return }

        enum EntryRef {
            case barcode(String, Date)
            case search(String, Date)

            var storedAt: Date {
                switch self {
                case .barcode(_, let date), .search(_, let date):
                    date
                }
            }

            var sortKey: String {
                switch self {
                case .barcode(let key, _):
                    "b:\(key)"
                case .search(let key, _):
                    "s:\(key)"
                }
            }
        }

        var refs: [EntryRef] = []
        refs.reserveCapacity(total)
        for (key, entry) in state.productsByBarcode {
            refs.append(.barcode(key, entry.storedAt))
        }
        for (key, entry) in state.searchesByQuery {
            refs.append(.search(key, entry.storedAt))
        }

        refs.sort { lhs, rhs in
            if lhs.storedAt != rhs.storedAt {
                return lhs.storedAt < rhs.storedAt
            }
            return lhs.sortKey < rhs.sortKey
        }

        let toEvict = total - maxEntries
        for ref in refs.prefix(toEvict) {
            switch ref {
            case .barcode(let key, _):
                state.productsByBarcode.removeValue(forKey: key)
            case .search(let key, _):
                state.searchesByQuery.removeValue(forKey: key)
            }
        }
    }

    private func loadIfNeeded() -> StoragePayload {
        if let payload {
            return payload
        }
        guard let data = try? Data(contentsOf: fileURL),
              let decoded = try? decoder.decode(StoragePayload.self, from: data)
        else {
            let empty = StoragePayload()
            payload = empty
            return empty
        }
        payload = decoded
        return decoded
    }

    private func save(_ state: StoragePayload) {
        payload = state
        let directory = fileURL.deletingLastPathComponent()
        try? fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        guard let data = try? encoder.encode(state) else { return }
        #if os(iOS) || os(tvOS) || os(watchOS) || os(visionOS)
        try? data.write(to: fileURL, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        #else
        try? data.write(to: fileURL, options: .atomic)
        #endif
    }
}
