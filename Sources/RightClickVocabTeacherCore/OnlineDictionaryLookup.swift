import Foundation

public protocol OnlineLookupProviding: Sendable {
    func lookup(_ query: String) async throws -> LookupResult
}

public enum OnlineLookupError: Error, Equatable, LocalizedError, Sendable {
    case invalidQuery
    case noDefinition(String)
    case networkUnavailable(String)

    public var errorDescription: String? {
        switch self {
        case .invalidQuery:
            "在线补查需要一个有效的英文单词。"
        case .noDefinition(let query):
            "在线词源也没有找到“\(query)”的释义。"
        case .networkUnavailable(let reason):
            "在线补查失败：\(reason)"
        }
    }
}

public struct OnlineDictionaryEntry: Equatable, Sendable {
    public let word: String
    public let definition: String
    public let sourceName: String

    public init(word: String, definition: String, sourceName: String) {
        self.word = word
        self.definition = definition
        self.sourceName = sourceName
    }
}

public struct WiktionarySearchResult: Equatable, Sendable {
    public let title: String
    public let description: String
    public let urlString: String

    public init(title: String, description: String, urlString: String) {
        self.title = title
        self.description = description
        self.urlString = urlString
    }
}

public struct OnlineDictionaryLookup: OnlineLookupProviding {
    public init() {}

    public func lookup(_ query: String) async throws -> LookupResult {
        let normalizedQuery = normalizedOnlineQuery(query)
        guard !normalizedQuery.isEmpty else {
            throw OnlineLookupError.invalidQuery
        }

        var lastError: Error?
        var datamuseEntries: [OnlineDictionaryEntry] = []

        do {
            datamuseEntries = try await fetchDatamuseEntries(for: normalizedQuery)
            if let entry = datamuseEntries.first(where: { !$0.definition.isEmpty }) {
                return LookupResult(
                    query: normalizedQuery,
                    definition: entry.definition,
                    lookupTerm: entry.word,
                    sourceName: entry.sourceName
                )
            }
        } catch {
            lastError = error
        }

        let preferredTerms = ([datamuseEntries.first?.word, normalizedQuery])
            .compactMap(\.self)
            .reduce(into: [String]()) { terms, term in
                if !terms.contains(term) {
                    terms.append(term)
                }
            }

        for term in preferredTerms {
            do {
                if let entry = try await fetchFreeDictionaryEntry(for: term) {
                    return LookupResult(
                        query: normalizedQuery,
                        definition: entry.definition,
                        lookupTerm: entry.word,
                        sourceName: entry.sourceName
                    )
                }
            } catch {
                lastError = error
            }
        }

        do {
            let wikiResults = try await fetchWiktionaryResults(for: normalizedQuery)
            if !wikiResults.isEmpty {
                return LookupResult(
                    query: normalizedQuery,
                    definition: formatWiktionaryResults(wikiResults),
                    lookupTerm: wikiResults[0].title,
                    sourceName: "Wiktionary"
                )
            }
        } catch {
            lastError = error
        }

        if let lastError {
            throw OnlineLookupError.networkUnavailable(lastError.localizedDescription)
        }

        throw OnlineLookupError.noDefinition(normalizedQuery)
    }

    private func fetchDatamuseEntries(for query: String) async throws -> [OnlineDictionaryEntry] {
        var components = URLComponents(string: "https://api.datamuse.com/words")
        components?.queryItems = [
            URLQueryItem(name: "sp", value: query),
            URLQueryItem(name: "md", value: "d"),
            URLQueryItem(name: "max", value: "8")
        ]

        guard let url = components?.url,
              let data = try await fetchData(from: url) else {
            return []
        }

        return try DatamuseParser.entries(from: data)
    }

    private func fetchFreeDictionaryEntry(for query: String) async throws -> OnlineDictionaryEntry? {
        guard let encodedQuery = query.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed),
              let url = URL(string: "https://api.dictionaryapi.dev/api/v2/entries/en/\(encodedQuery)"),
              let data = try await fetchData(from: url) else {
            return nil
        }

        return try FreeDictionaryParser.entry(from: data)
    }

    private func fetchWiktionaryResults(for query: String) async throws -> [WiktionarySearchResult] {
        var components = URLComponents(string: "https://en.wiktionary.org/w/api.php")
        components?.queryItems = [
            URLQueryItem(name: "action", value: "opensearch"),
            URLQueryItem(name: "search", value: query),
            URLQueryItem(name: "namespace", value: "0"),
            URLQueryItem(name: "limit", value: "8"),
            URLQueryItem(name: "profile", value: "fuzzy"),
            URLQueryItem(name: "format", value: "json")
        ]

        guard let url = components?.url,
              let data = try await fetchData(from: url) else {
            return []
        }

        return try WiktionaryOpenSearchParser.results(from: data)
    }

    private func fetchData(from url: URL) async throws -> Data? {
        let (data, response) = try await URLSession.shared.data(from: url)
        guard let httpResponse = response as? HTTPURLResponse,
              (200..<300).contains(httpResponse.statusCode) else {
            return nil
        }
        return data
    }

    private func formatWiktionaryResults(_ results: [WiktionarySearchResult]) -> String {
        let lines = results.prefix(8).map { result -> String in
            let description = result.description.isEmpty ? "Wiktionary 词条" : result.description
            return "- \(result.title): \(description)\n  \(result.urlString)"
        }

        return """
        在线词源没有返回直接释义，但 Wiktionary 找到了相近词条：

        \(lines.joined(separator: "\n"))
        """
    }
}

public enum DatamuseParser {
    private struct Word: Decodable {
        let word: String
        let defs: [String]?
    }

    public static func entries(from data: Data) throws -> [OnlineDictionaryEntry] {
        try JSONDecoder().decode([Word].self, from: data).compactMap { word in
            let definition = formattedDatamuseDefinition(word.defs ?? [])
            guard !definition.isEmpty else {
                return OnlineDictionaryEntry(
                    word: word.word,
                    definition: "",
                    sourceName: "Datamuse"
                )
            }

            return OnlineDictionaryEntry(
                word: word.word,
                definition: definition,
                sourceName: "Datamuse"
            )
        }
    }

    private static func formattedDatamuseDefinition(_ rawDefinitions: [String]) -> String {
        let definitions = rawDefinitions.prefix(5).map { rawDefinition in
            let parts = rawDefinition.split(separator: "\t", maxSplits: 1).map(String.init)
            if parts.count == 2 {
                return "\(parts[0]). \(parts[1])"
            }
            return rawDefinition
        }

        return definitions.joined(separator: "\n")
    }
}

public enum FreeDictionaryParser {
    private struct Entry: Decodable {
        let word: String?
        let meanings: [Meaning]?
    }

    private struct Meaning: Decodable {
        let partOfSpeech: String?
        let definitions: [Definition]?
    }

    private struct Definition: Decodable {
        let definition: String?
        let example: String?
    }

    public static func entry(from data: Data) throws -> OnlineDictionaryEntry? {
        let entries = try JSONDecoder().decode([Entry].self, from: data)
        guard let entry = entries.first else {
            return nil
        }

        var lines: [String] = []
        for meaning in entry.meanings ?? [] {
            for definition in meaning.definitions?.prefix(2) ?? [] {
                guard let definitionText = definition.definition,
                      !definitionText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                    continue
                }

                let partOfSpeech = meaning.partOfSpeech ?? "definition"
                var line = "\(partOfSpeech). \(definitionText)"
                if let example = definition.example,
                   !example.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    line += "\nExample: \(example)"
                }
                lines.append(line)
            }

            if lines.count >= 5 {
                break
            }
        }

        guard !lines.isEmpty else {
            return nil
        }

        return OnlineDictionaryEntry(
            word: entry.word ?? "",
            definition: lines.prefix(5).joined(separator: "\n"),
            sourceName: "Free Dictionary"
        )
    }
}

public enum WiktionaryOpenSearchParser {
    public static func results(from data: Data) throws -> [WiktionarySearchResult] {
        let object = try JSONSerialization.jsonObject(with: data)
        guard let payload = object as? [Any],
              payload.count >= 4,
              let titles = payload[1] as? [String],
              let descriptions = payload[2] as? [String],
              let urls = payload[3] as? [String] else {
            return []
        }

        return titles.enumerated().map { index, title in
            WiktionarySearchResult(
                title: title,
                description: index < descriptions.count ? descriptions[index] : "",
                urlString: index < urls.count ? urls[index] : ""
            )
        }
    }
}

private func normalizedOnlineQuery(_ query: String) -> String {
    query
        .trimmingCharacters(in: .whitespacesAndNewlines)
        .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX"))
        .lowercased()
}
