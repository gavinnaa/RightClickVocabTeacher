import Foundation

public struct EnhancedLexiconEntry: Equatable, Sendable {
    public let term: String
    public let aliases: [String]
    public let partOfSpeech: String
    public let englishDefinition: String
    public let chineseDefinition: String
    public let example: String
    public let sourceName: String

    public init(
        term: String,
        aliases: [String] = [],
        partOfSpeech: String,
        englishDefinition: String,
        chineseDefinition: String,
        example: String = "",
        sourceName: String = "内置增强词库"
    ) {
        self.term = term
        self.aliases = aliases
        self.partOfSpeech = partOfSpeech
        self.englishDefinition = englishDefinition
        self.chineseDefinition = chineseDefinition
        self.example = example
        self.sourceName = sourceName
    }

    public var lookupResultDefinition: String {
        var lines = ["\(term)  \(partOfSpeech)"]

        if !chineseDefinition.isEmpty {
            lines.append(chineseDefinition)
        }

        if !englishDefinition.isEmpty {
            lines.append(englishDefinition)
        }

        if !example.isEmpty {
            lines.append("Example: \(example)")
        }

        lines.append("Source: \(sourceName)")
        return lines.joined(separator: "\n")
    }
}

public protocol EnhancedLexiconLooking: LexiconProviding {
    func lookup(_ query: String) -> EnhancedLexiconEntry?
}

public final class BundledEnhancedLexicon: EnhancedLexiconLooking, @unchecked Sendable {
    private let resourceURL: URL?
    private let lock = NSLock()
    private var cachedEntriesByKey: [String: EnhancedLexiconEntry]?

    public init(resourceURL: URL? = nil) {
        self.resourceURL = resourceURL
    }

    public func lookup(_ query: String) -> EnhancedLexiconEntry? {
        entriesByKey()[Self.normalizedKey(for: query)]
    }

    public func words() -> [String] {
        Array(entriesByKey().keys).sorted()
    }

    private func entriesByKey() -> [String: EnhancedLexiconEntry] {
        lock.lock()
        defer { lock.unlock() }

        if let cachedEntriesByKey {
            return cachedEntriesByKey
        }

        let entries = loadEntries()
        var entriesByKey: [String: EnhancedLexiconEntry] = [:]
        for entry in entries {
            let termKey = Self.normalizedKey(for: entry.term)
            if entriesByKey[termKey] == nil {
                entriesByKey[termKey] = entry
            }
            for alias in entry.aliases {
                let aliasKey = Self.normalizedKey(for: alias)
                if entriesByKey[aliasKey] == nil {
                    entriesByKey[aliasKey] = entry
                }
            }
        }

        cachedEntriesByKey = entriesByKey
        return entriesByKey
    }

    private func loadEntries() -> [EnhancedLexiconEntry] {
        if let resourceURL,
           let contents = try? String(contentsOf: resourceURL, encoding: .utf8) {
            return Self.parseTSV(contents)
        }

        return bundledResourceURLs().flatMap { url -> [EnhancedLexiconEntry] in
            guard let contents = try? String(contentsOf: url, encoding: .utf8) else {
                return []
            }
            return Self.parseTSV(contents)
        }
    }

    private func bundledResourceURLs() -> [URL] {
        [
            "EnhancedLexicon",
            "WordNetLexicon"
        ].compactMap { name in
            Bundle.module.url(forResource: name, withExtension: "tsv")
                ?? Bundle.main.url(forResource: name, withExtension: "tsv")
        }
    }

    public static func parseTSV(_ contents: String) -> [EnhancedLexiconEntry] {
        contents
            .split(whereSeparator: \.isNewline)
            .compactMap { rawLine in
                let line = String(rawLine)
                guard !line.trimmingCharacters(in: .whitespaces).isEmpty,
                      !line.hasPrefix("#") else {
                    return nil
                }

                let columns = line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
                guard columns.count >= 7 else {
                    return nil
                }

                let term = columns[0].trimmingCharacters(in: .whitespacesAndNewlines)
                guard !term.isEmpty else {
                    return nil
                }

                let aliases = columns[1]
                    .split(separator: "|")
                    .map { String($0).trimmingCharacters(in: .whitespacesAndNewlines) }
                    .filter { !$0.isEmpty }

                return EnhancedLexiconEntry(
                    term: term,
                    aliases: aliases,
                    partOfSpeech: columns[2].trimmingCharacters(in: .whitespacesAndNewlines),
                    englishDefinition: columns[3].trimmingCharacters(in: .whitespacesAndNewlines),
                    chineseDefinition: columns[4].trimmingCharacters(in: .whitespacesAndNewlines),
                    example: columns[5].trimmingCharacters(in: .whitespacesAndNewlines),
                    sourceName: columns[6].trimmingCharacters(in: .whitespacesAndNewlines)
                )
            }
    }

    private static func normalizedKey(for query: String) -> String {
        query
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX"))
            .lowercased()
    }
}

public struct CompositeLexiconProvider: LexiconProviding {
    private let providers: [any LexiconProviding]

    public init(_ providers: [any LexiconProviding]) {
        self.providers = providers
    }

    public func words() -> [String] {
        var seen = Set<String>()
        var words: [String] = []

        for provider in providers {
            for word in provider.words() {
                let normalizedWord = word
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                    .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX"))
                    .lowercased()

                guard !normalizedWord.isEmpty,
                      seen.insert(normalizedWord).inserted else {
                    continue
                }

                words.append(normalizedWord)
            }
        }

        return words.sorted()
    }
}
