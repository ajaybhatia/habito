import Foundation
import SwiftData

nonisolated struct JournalSearchMatch: Equatable, Sendable, Identifiable {
    let entryID: UUID
    let dayKey: DayKey
    let snippet: String
    let matchedBody: Bool
    let matchedTagNames: [String]
    let tagIDs: [UUID]

    var id: DayKey { dayKey }
}

/// Service managing daily journal entries, tags, search, and shared mood persistence via `BodyService`.
final class JournalService {
    private let context: ModelContext
    private let bodyService: BodyService
    private let clock: any Clock
    private let deviceID: String
    private let calendarProvider: () -> Calendar

    init(
        context: ModelContext,
        bodyService: BodyService? = nil,
        clock: any Clock = SystemClock(),
        deviceID: String,
        calendarProvider: @escaping () -> Calendar = { DayKey.isoCalendar() }
    ) {
        self.context = context
        self.bodyService = bodyService ?? BodyService(
            context: context,
            clock: clock,
            deviceID: deviceID,
            calendarProvider: calendarProvider
        )
        self.clock = clock
        self.deviceID = deviceID
        self.calendarProvider = calendarProvider
    }

    // MARK: - Entries

    func entry(on dayKey: DayKey) throws -> JournalEntry? {
        let targetID = JournalEntry.deterministicID(dayKey: dayKey)
        var descriptor = FetchDescriptor<JournalEntry>(
            predicate: #Predicate { $0.id == targetID && $0.deletedAt == nil }
        )
        descriptor.fetchLimit = 1
        return try context.fetch(descriptor).first
    }

    @discardableResult
    func saveEntry(
        dayKey: DayKey,
        bodyMarkdown: String,
        tagIDs: [UUID],
        mood: Int? = nil,
        clearMoodIfNil: Bool = false
    ) throws -> JournalEntry? {
        let now = try validateDateAndNow(dayKey)
        let validatedBody = try JournalValidator.validateBody(bodyMarkdown)
        let uniqueTagIDs = deduplicateUUIDs(tagIDs)

        if let mood {
            try bodyService.setMetric(kind: .mood, value: Double(mood), on: dayKey)
        } else if clearMoodIfNil {
            try bodyService.deleteMetric(kind: .mood, on: dayKey)
        }

        let hasMood = (try bodyService.metric(kind: .mood, on: dayKey)) != nil

        let existing = try entry(on: dayKey)
        if validatedBody.isEmpty && uniqueTagIDs.isEmpty {
            if let existing,
               try pruneIfEmpty(
                   existing,
                   bodyMarkdown: validatedBody,
                   tagIDs: uniqueTagIDs,
                   at: now
               ) {
                try StoreHelpers.saveOrRollback(context)
                return nil
            } else if existing == nil, !hasMood {
                return nil
            }
        }

        return try upsertEntry(
            dayKey: dayKey,
            bodyMarkdown: validatedBody,
            tagIDs: uniqueTagIDs,
            at: now
        )
    }

    func clearMood(on dayKey: DayKey) throws {
        let existing = try entry(on: dayKey)
        _ = try saveEntry(
            dayKey: dayKey,
            bodyMarkdown: existing?.bodyMarkdown ?? "",
            tagIDs: existing?.tagIDs ?? [],
            mood: nil,
            clearMoodIfNil: true
        )
    }

    @discardableResult
    func appendText(_ text: String, on dayKey: DayKey) throws -> JournalEntry {
        let now = try validateDateAndNow(dayKey)
        let validatedAppend = try JournalValidator.validateAppendText(text)
        let existing = try entry(on: dayKey)
        let currentBody = existing?.bodyMarkdown ?? ""
        let combined = currentBody.isEmpty
            ? validatedAppend
            : "\(currentBody)\n\n\(validatedAppend)"
        let validatedCombined = try JournalValidator.validateBody(combined)

        return try upsertEntry(
            dayKey: dayKey,
            bodyMarkdown: validatedCombined,
            tagIDs: existing?.tagIDs ?? [],
            at: now
        )
    }

    // MARK: - Tags

    func allTags() throws -> [JournalTag] {
        let descriptor = FetchDescriptor<JournalTag>(
            predicate: #Predicate { $0.deletedAt == nil }
        )
        return try context.fetch(descriptor).sorted {
            $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
        }
    }

    @discardableResult
    func createOrFetchTag(name: String) throws -> JournalTag {
        let (validatedName, normalized) = try JournalValidator.validateTagName(name)
        var descriptor = FetchDescriptor<JournalTag>(
            predicate: #Predicate { $0.normalizedName == normalized }
        )
        descriptor.fetchLimit = 1

        let now = clock.now()
        if let existing = try context.fetch(descriptor).first {
            if existing.deletedAt != nil {
                existing.name = validatedName
                existing.deletedAt = nil
                StoreHelpers.stamp(existing, at: now, deviceID: deviceID)
                try StoreHelpers.saveOrRollback(context)
            }
            return existing
        }

        let tag = JournalTag(
            name: validatedName,
            normalizedName: normalized,
            createdAt: now,
            updatedAt: now,
            deletedAt: nil,
            isDirty: true,
            modifiedByDeviceID: deviceID
        )
        context.insert(tag)
        try StoreHelpers.saveOrRollback(context)
        return tag
    }

    func deleteTag(id: UUID) throws {
        var tagDescriptor = FetchDescriptor<JournalTag>(
            predicate: #Predicate { $0.id == id && $0.deletedAt == nil }
        )
        tagDescriptor.fetchLimit = 1
        guard let tag = try context.fetch(tagDescriptor).first else { return }

        let now = clock.now()
        StoreHelpers.softDelete(tag, at: now, deviceID: deviceID)

        let entryDescriptor = FetchDescriptor<JournalEntry>(
            predicate: #Predicate { $0.deletedAt == nil }
        )
        let entries = try context.fetch(entryDescriptor)
        for entry in entries where entry.tagIDs.contains(id) {
            var remaining = entry.tagIDs
            remaining.removeAll { $0 == id }
            if try pruneIfEmpty(
                entry,
                bodyMarkdown: entry.bodyMarkdown,
                tagIDs: remaining,
                at: now
            ) {
                continue
            }
            entry.tagIDs = remaining
            StoreHelpers.stamp(entry, at: now, deviceID: deviceID)
        }
        try StoreHelpers.saveOrRollback(context)
    }

    // MARK: - Search & Calendar Markers

    func searchEntries(query: String, tagID: UUID? = nil) throws -> [JournalSearchMatch] {
        let foldedQuery = Self.foldForSearch(query)
        let entryDescriptor = FetchDescriptor<JournalEntry>(
            predicate: #Predicate { $0.deletedAt == nil },
            sortBy: [SortDescriptor(\.dayKey, order: .reverse)]
        )
        let entries = try context.fetch(entryDescriptor)
        let tags = try allTags()
        var tagByID: [UUID: JournalTag] = [:]
        for tag in tags {
            tagByID[tag.id] = tag
        }

        var matches: [JournalSearchMatch] = []
        for entry in entries {
            guard let dayKey = DayKey(rawValue: entry.dayKey) else { continue }
            if let tagID, !entry.tagIDs.contains(tagID) {
                continue
            }

            let entryTags = entry.tagIDs.compactMap { tagByID[$0] }
            if foldedQuery.isEmpty {
                let snippet = Self.makeSnippet(body: entry.bodyMarkdown, foldedQuery: "")
                matches.append(
                    JournalSearchMatch(
                        entryID: entry.id,
                        dayKey: dayKey,
                        snippet: snippet,
                        matchedBody: false,
                        matchedTagNames: entryTags.map(\.name),
                        tagIDs: entry.tagIDs
                    )
                )
                continue
            }

            let foldedBody = Self.foldForSearch(entry.bodyMarkdown)
            let bodyMatched = foldedBody.contains(foldedQuery)
            let matchedTags = entryTags
                .filter { Self.foldForSearch($0.name).contains(foldedQuery) }
                .map(\.name)

            guard bodyMatched || !matchedTags.isEmpty else { continue }

            let snippet = Self.makeSnippet(body: entry.bodyMarkdown, foldedQuery: foldedQuery)
            matches.append(
                JournalSearchMatch(
                    entryID: entry.id,
                    dayKey: dayKey,
                    snippet: snippet,
                    matchedBody: bodyMatched,
                    matchedTagNames: matchedTags,
                    tagIDs: entry.tagIDs
                )
            )
        }
        return matches
    }

    func entryDayKeys(year: Int, month: Int) throws -> Set<DayKey> {
        guard (1...9999).contains(year), (1...12).contains(month) else {
            return []
        }
        let prefix = String(format: "%04d-%02d-", year, month)
        let startRaw = prefix + "01"
        let endRaw = prefix + "31"
        let descriptor = FetchDescriptor<JournalEntry>(
            predicate: #Predicate {
                $0.dayKey >= startRaw
                    && $0.dayKey <= endRaw
                    && $0.deletedAt == nil
            }
        )
        let entries = try context.fetch(descriptor)
        var days: Set<DayKey> = []
        for entry in entries {
            guard let dayKey = DayKey(rawValue: entry.dayKey) else { continue }
            days.insert(dayKey)
        }
        return days
    }

    // MARK: - Helpers

    private func pruneIfEmpty(
        _ entry: JournalEntry,
        bodyMarkdown: String,
        tagIDs: [UUID],
        at now: Date
    ) throws -> Bool {
        let hasBody = !bodyMarkdown.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        guard !hasBody, tagIDs.isEmpty, let dayKey = DayKey(rawValue: entry.dayKey) else {
            return false
        }
        let hasMood = try bodyService.metric(kind: .mood, on: dayKey) != nil
        guard !hasMood else { return false }
        entry.bodyMarkdown = bodyMarkdown
        entry.tagIDs = tagIDs
        StoreHelpers.softDelete(entry, at: now, deviceID: deviceID)
        return true
    }

    private func validateDateAndNow(_ dayKey: DayKey) throws -> Date {
        let now = clock.now()
        let today = DayKey.dayKey(for: now, calendar: calendarProvider())
        try JournalValidator.validateNotFuture(dayKey, today: today)
        return now
    }

    private func upsertEntry(
        dayKey: DayKey,
        bodyMarkdown: String,
        tagIDs: [UUID],
        at now: Date
    ) throws -> JournalEntry {
        let targetID = JournalEntry.deterministicID(dayKey: dayKey)
        var descriptor = FetchDescriptor<JournalEntry>(
            predicate: #Predicate { $0.id == targetID }
        )
        descriptor.fetchLimit = 1

        if let existing = try context.fetch(descriptor).first {
            existing.bodyMarkdown = bodyMarkdown
            existing.tagIDs = tagIDs
            existing.deletedAt = nil
            StoreHelpers.stamp(existing, at: now, deviceID: deviceID)
            try StoreHelpers.saveOrRollback(context)
            return existing
        }

        let entry = JournalEntry(
            id: targetID,
            dayKey: dayKey.rawValue,
            bodyMarkdown: bodyMarkdown,
            tagIDs: tagIDs,
            createdAt: now,
            updatedAt: now,
            deletedAt: nil,
            isDirty: true,
            modifiedByDeviceID: deviceID
        )
        context.insert(entry)
        try StoreHelpers.saveOrRollback(context)
        return entry
    }

    private func deduplicateUUIDs(_ ids: [UUID]) -> [UUID] {
        var seen: Set<UUID> = []
        var result: [UUID] = []
        for id in ids where seen.insert(id).inserted {
            result.append(id)
        }
        return result
    }

    private static func foldForSearch(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX"))
    }

    private static func makeSnippet(body: String, foldedQuery: String, maxLength: Int = 120) -> String {
        let singleLine = body
            .replacingOccurrences(of: "\n", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !singleLine.isEmpty else { return "" }
        guard !foldedQuery.isEmpty else {
            return singleLine.count <= maxLength
                ? singleLine
                : String(singleLine.prefix(maxLength)) + "…"
        }

        let range = singleLine.range(
            of: foldedQuery,
            options: [.caseInsensitive, .diacriticInsensitive],
            locale: Locale(identifier: "en_US_POSIX")
        )
        guard let range else {
            return singleLine.count <= maxLength
                ? singleLine
                : String(singleLine.prefix(maxLength)) + "…"
        }

        let matchStart = singleLine.distance(from: singleLine.startIndex, to: range.lowerBound)
        let leading = max(0, matchStart - 30)
        let startIndex = singleLine.index(singleLine.startIndex, offsetBy: leading)
        let available = singleLine.distance(from: startIndex, to: singleLine.endIndex)
        let length = min(available, maxLength)
        let endIndex = singleLine.index(startIndex, offsetBy: length)
        let prefix = leading > 0 ? "…" : ""
        let suffix = endIndex < singleLine.endIndex ? "…" : ""
        return prefix + String(singleLine[startIndex..<endIndex]) + suffix
    }
}
