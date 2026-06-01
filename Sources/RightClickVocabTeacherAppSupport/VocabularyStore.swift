import Foundation

@MainActor public protocol VocabularyStoring: AnyObject {
    @discardableResult
    func recordLookup(query: String, definition: String) throws -> VocabularyEntry
    @discardableResult
    func markLearning(query: String) throws -> VocabularyEntry?
    @discardableResult
    func recordReview(query: String, remembered: Bool) throws -> VocabularyEntry?
    func allEntries() -> [VocabularyEntry]
    func learningEntries() -> [VocabularyEntry]
    func dueLearningEntries(now: Date?) -> [VocabularyEntry]
}

@MainActor public final class VocabularyStore: VocabularyStoring {
    private static let firstReviewInterval: TimeInterval = 24 * 60 * 60
    private static let secondReviewInterval: TimeInterval = 3 * 24 * 60 * 60

    private let storageURL: URL
    private let dateProvider: () -> Date
    private let fileManager: FileManager
    private var entriesByKey: [String: VocabularyEntry] = [:]

    public init(
        storageURL: URL = VocabularyStore.defaultStorageURL(),
        fileManager: FileManager = .default,
        dateProvider: @escaping () -> Date = Date.init
    ) {
        self.storageURL = storageURL
        self.fileManager = fileManager
        self.dateProvider = dateProvider
        loadFromDisk()
    }

    public static func defaultStorageURL(fileManager: FileManager = .default) -> URL {
        let baseURL = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask)
            .first
            ?? fileManager.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support")

        return baseURL
            .appendingPathComponent("RightClickVocabTeacher", isDirectory: true)
            .appendingPathComponent("vocabulary.json")
    }

    @discardableResult
    public func recordLookup(query: String, definition: String) throws -> VocabularyEntry {
        let now = dateProvider()
        let key = Self.normalizedKey(for: query)

        if var entry = entriesByKey[key] {
            entry.query = query
            entry.definition = definition
            entry.lookupCount += 1
            entry.updatedAt = now
            entry.lastLookupAt = now
            entriesByKey[key] = entry
            try saveToDisk()
            return entry
        }

        let entry = VocabularyEntry(
            query: query,
            normalizedQuery: key,
            definition: definition,
            lookupCount: 1,
            createdAt: now,
            updatedAt: now,
            lastLookupAt: now
        )
        entriesByKey[key] = entry
        try saveToDisk()
        return entry
    }

    @discardableResult
    public func markLearning(query: String) throws -> VocabularyEntry? {
        let now = dateProvider()
        let key = Self.normalizedKey(for: query)
        guard var entry = entriesByKey[key] else {
            return nil
        }

        entry.isLearning = true
        entry.correctStreak = 0
        entry.updatedAt = now
        entry.nextReviewAt = now
        entriesByKey[key] = entry
        try saveToDisk()
        return entry
    }

    @discardableResult
    public func recordReview(query: String, remembered: Bool) throws -> VocabularyEntry? {
        let now = dateProvider()
        let key = Self.normalizedKey(for: query)
        guard var entry = entriesByKey[key] else {
            return nil
        }

        entry.lastReviewedAt = now
        entry.updatedAt = now

        if remembered {
            entry.correctStreak += 1
            if entry.correctStreak >= 3 {
                entry.isLearning = false
                entry.nextReviewAt = nil
            } else {
                entry.isLearning = true
                entry.nextReviewAt = now.addingTimeInterval(Self.reviewInterval(forCorrectStreak: entry.correctStreak))
            }
        } else {
            entry.correctStreak = 0
            entry.isLearning = true
            entry.nextReviewAt = now.addingTimeInterval(Self.firstReviewInterval)
        }

        entriesByKey[key] = entry
        try saveToDisk()
        return entry
    }

    public func allEntries() -> [VocabularyEntry] {
        entriesByKey.values.sorted {
            if $0.lastLookupAt == $1.lastLookupAt {
                return $0.query.localizedCaseInsensitiveCompare($1.query) == .orderedAscending
            }
            return $0.lastLookupAt > $1.lastLookupAt
        }
    }

    public func learningEntries() -> [VocabularyEntry] {
        allEntries().filter(\.isLearning)
    }

    public func dueLearningEntries(now: Date? = nil) -> [VocabularyEntry] {
        let referenceDate = now ?? dateProvider()

        return learningEntries().filter { entry in
            guard let nextReviewAt = entry.nextReviewAt else {
                return true
            }
            return nextReviewAt <= referenceDate
        }
    }

    public static func normalizedKey(for query: String) -> String {
        query
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX"))
            .lowercased()
    }

    private static func reviewInterval(forCorrectStreak correctStreak: Int) -> TimeInterval {
        switch correctStreak {
        case 0, 1:
            firstReviewInterval
        case 2:
            secondReviewInterval
        default:
            0
        }
    }

    private func loadFromDisk() {
        guard fileManager.fileExists(atPath: storageURL.path),
              let data = try? Data(contentsOf: storageURL),
              let entries = try? JSONDecoder().decode([VocabularyEntry].self, from: data) else {
            entriesByKey = [:]
            return
        }

        entriesByKey = Dictionary(uniqueKeysWithValues: entries.map { entry in
            (entry.normalizedQuery, entry)
        })
    }

    private func saveToDisk() throws {
        try fileManager.createDirectory(
            at: storageURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(allEntries())
        try data.write(to: storageURL, options: .atomic)
    }
}
