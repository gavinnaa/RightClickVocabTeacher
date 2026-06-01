import Foundation
import NaturalLanguage

public enum LookupSuggestionReason: String, Equatable, Sendable {
    case wordForm
    case history
    case prefix
    case spelling
}

public struct LookupSuggestion: Equatable, Sendable {
    public let term: String
    public let reason: LookupSuggestionReason
    public let score: Int

    public init(term: String, reason: LookupSuggestionReason, score: Int) {
        self.term = term
        self.reason = reason
        self.score = score
    }
}

public protocol LexiconProviding: Sendable {
    func words() -> [String]
}

public protocol SuggestionProviding: Sendable {
    func suggestions(
        for query: String,
        history: [String],
        limit: Int
    ) -> [LookupSuggestion]
}

public protocol LookupEngining: Sendable {
    func lookup(_ input: LookupInput, history: [String]) throws -> LookupResult
    func suggestions(for query: String, history: [String], limit: Int) -> [LookupSuggestion]
}

public final class SystemLexiconProvider: LexiconProviding, @unchecked Sendable {
    private let fileURL: URL
    private let lock = NSLock()
    private var cachedWords: [String]?

    public init(fileURL: URL = URL(fileURLWithPath: "/usr/share/dict/words")) {
        self.fileURL = fileURL
    }

    public func words() -> [String] {
        lock.lock()
        defer { lock.unlock() }

        if let cachedWords {
            return cachedWords
        }

        let loadedWords = loadWords()
        cachedWords = loadedWords
        return loadedWords
    }

    private func loadWords() -> [String] {
        guard let contents = try? String(contentsOf: fileURL, encoding: .utf8) else {
            return []
        }

        var seen = Set<String>()
        var words: [String] = []

        for line in contents.split(whereSeparator: \.isNewline) {
            let word = Self.normalizedWord(String(line))
            guard isUsefulLexiconWord(word),
                  seen.insert(word).inserted else {
                continue
            }
            words.append(word)
        }

        return words.sorted()
    }

    private static func normalizedWord(_ word: String) -> String {
        word
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX"))
            .lowercased()
    }
}

public final class LocalSuggestionProvider: SuggestionProviding, @unchecked Sendable {
    private struct Candidate {
        var term: String
        var reason: LookupSuggestionReason
        var score: Int
    }

    private struct LexiconIndex {
        let words: [String]
        let wordSet: Set<String>
        let wordsByFirstLetter: [Character: [String]]
        let wordsByLength: [Int: [String]]
    }

    private let lexiconProvider: any LexiconProviding
    private let lock = NSLock()
    private var cachedIndex: LexiconIndex?

    public init(lexiconProvider: any LexiconProviding = SystemLexiconProvider()) {
        self.lexiconProvider = lexiconProvider
    }

    public func suggestions(
        for query: String,
        history: [String] = [],
        limit: Int = 8
    ) -> [LookupSuggestion] {
        let normalizedQuery = Self.normalizedWord(query)
        guard normalizedQuery.count >= 2,
              limit > 0 else {
            return []
        }

        var candidates: [String: Candidate] = [:]
        let index = lexiconIndex()
        let historySet = Set(history.map(Self.normalizedWord).filter(isUsefulLexiconWord))

        for (offset, term) in WordFormGenerator.candidates(for: normalizedQuery).enumerated() {
            guard index.wordSet.contains(term) || historySet.contains(term) else {
                continue
            }
            add(
                term: term,
                reason: .wordForm,
                score: 10_000 - offset,
                query: normalizedQuery,
                candidates: &candidates
            )
        }

        addHistorySuggestions(
            history: history,
            query: normalizedQuery,
            candidates: &candidates
        )

        addPrefixSuggestions(
            from: index,
            query: normalizedQuery,
            candidates: &candidates
        )
        addSpellingSuggestions(
            from: index,
            query: normalizedQuery,
            candidates: &candidates
        )

        return candidates.values
            .sorted {
                if $0.score == $1.score {
                    return $0.term.localizedCaseInsensitiveCompare($1.term) == .orderedAscending
                }
                return $0.score > $1.score
            }
            .prefix(limit)
            .map { LookupSuggestion(term: $0.term, reason: $0.reason, score: $0.score) }
    }

    private func addHistorySuggestions(
        history: [String],
        query: String,
        candidates: inout [String: Candidate]
    ) {
        for (offset, historicalTerm) in history.enumerated() {
            let term = Self.normalizedWord(historicalTerm)
            guard isUsefulLexiconWord(term),
                  term != query else {
                continue
            }

            if term.hasPrefix(query) {
                add(
                    term: term,
                    reason: .history,
                    score: 9_500 - offset,
                    query: query,
                    candidates: &candidates
                )
                continue
            }

            let maxDistance = query.count <= 4 ? 1 : 2
            if let distance = limitedEditDistance(query, term, limit: maxDistance) {
                add(
                    term: term,
                    reason: .history,
                    score: 8_900 - distance * 120 - offset,
                    query: query,
                    candidates: &candidates
                )
            }
        }
    }

    private func addPrefixSuggestions(
        from index: LexiconIndex,
        query: String,
        candidates: inout [String: Candidate]
    ) {
        let pool = wordsSharingFirstLetter(with: query, in: index)
        var addedCount = 0

        for word in pool where word.hasPrefix(query) && word != query {
            add(
                term: word,
                reason: .prefix,
                score: 7_000 - min(word.count - query.count, 500),
                query: query,
                candidates: &candidates
            )
            addedCount += 1
            if addedCount >= 80 {
                return
            }
        }
    }

    private func addSpellingSuggestions(
        from index: LexiconIndex,
        query: String,
        candidates: inout [String: Candidate]
    ) {
        let maxDistance = query.count <= 4 ? 1 : 2
        let lengthRange = max(1, query.count - maxDistance)...(query.count + maxDistance)
        var checked = 0

        for length in lengthRange {
            for word in index.wordsByLength[length] ?? [] {
                guard word != query,
                      shouldCompareSpelling(query: query, word: word) else {
                    continue
                }

                checked += 1
                if checked > 12_000 {
                    return
                }

                guard let distance = limitedEditDistance(query, word, limit: maxDistance) else {
                    continue
                }

                add(
                    term: word,
                    reason: .spelling,
                    score: 6_000 - distance * 180 - abs(word.count - query.count),
                    query: query,
                    candidates: &candidates
                )
            }
        }
    }

    private func add(
        term: String,
        reason: LookupSuggestionReason,
        score: Int,
        query: String,
        candidates: inout [String: Candidate]
    ) {
        guard isUsefulLexiconWord(term),
              term != query else {
            return
        }

        let normalizedTerm = Self.normalizedWord(term)
        if let existing = candidates[normalizedTerm],
           existing.score >= score {
            return
        }

        candidates[normalizedTerm] = Candidate(
            term: normalizedTerm,
            reason: reason,
            score: score
        )
    }

    private func lexiconIndex() -> LexiconIndex {
        lock.lock()
        defer { lock.unlock() }

        if let cachedIndex {
            return cachedIndex
        }

        let words = lexiconProvider.words()
        var wordsByFirstLetter: [Character: [String]] = [:]
        var wordsByLength: [Int: [String]] = [:]

        for word in words {
            guard let firstLetter = word.first else {
                continue
            }
            wordsByFirstLetter[firstLetter, default: []].append(word)
            wordsByLength[word.count, default: []].append(word)
        }

        let index = LexiconIndex(
            words: words,
            wordSet: Set(words),
            wordsByFirstLetter: wordsByFirstLetter,
            wordsByLength: wordsByLength
        )
        cachedIndex = index
        return index
    }

    private func wordsSharingFirstLetter(with query: String, in index: LexiconIndex) -> [String] {
        guard let firstLetter = query.first else {
            return []
        }
        return index.wordsByFirstLetter[firstLetter] ?? []
    }

    private func shouldCompareSpelling(query: String, word: String) -> Bool {
        guard let queryFirst = query.first,
              let wordFirst = word.first,
              queryFirst == wordFirst else {
            return false
        }

        if query.count <= 4 {
            return abs(query.count - word.count) <= 1
        }

        return true
    }

    private static func normalizedWord(_ word: String) -> String {
        word
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX"))
            .lowercased()
    }
}

public struct LookupEngine: LookupEngining {
    private let dictionaryLookup: any DictionaryLooking
    private let enhancedLexicon: any EnhancedLexiconLooking
    private let suggestionProvider: any SuggestionProviding

    public init(
        dictionaryLookup: any DictionaryLooking = DictionaryLookup(),
        enhancedLexicon: any EnhancedLexiconLooking = BundledEnhancedLexicon(),
        suggestionProvider: any SuggestionProviding = LocalSuggestionProvider()
    ) {
        self.dictionaryLookup = dictionaryLookup
        self.enhancedLexicon = enhancedLexicon
        self.suggestionProvider = suggestionProvider
    }

    public func lookup(_ input: LookupInput, history: [String] = []) throws -> LookupResult {
        do {
            return try dictionaryLookup.lookup(input)
        } catch LookupError.noDefinition {
            if let enhancedResult = enhancedLookupResult(for: input.query, originalQuery: input.query) {
                return enhancedResult
            }

            return try lookupWordFormCandidates(for: input, history: history)
        } catch {
            throw error
        }
    }

    public func suggestions(
        for query: String,
        history: [String] = [],
        limit: Int = 8
    ) -> [LookupSuggestion] {
        suggestionProvider.suggestions(
            for: query,
            history: history,
            limit: limit
        )
    }

    private func lookupWordFormCandidates(
        for input: LookupInput,
        history: [String]
    ) throws -> LookupResult {
        for candidate in WordFormGenerator.candidates(for: input.query) {
            let candidateInput = LookupInput(
                originalSelection: input.originalSelection,
                query: candidate
            )

            do {
                let result = try dictionaryLookup.lookup(candidateInput)
                return LookupResult(
                    query: input.query,
                    definition: result.definition,
                    lookupTerm: result.query,
                    sourceName: result.sourceName
                )
            } catch LookupError.noDefinition {
                if let enhancedResult = enhancedLookupResult(for: candidate, originalQuery: input.query) {
                    return enhancedResult
                }
                continue
            }
        }

        let suggestions = suggestionProvider.suggestions(
            for: input.query,
            history: history,
            limit: 8
        )
        throw LookupError.noDefinitionWithSuggestions(
            query: input.query,
            suggestions: suggestions
        )
    }

    private func enhancedLookupResult(for query: String, originalQuery: String) -> LookupResult? {
        guard let entry = enhancedLexicon.lookup(query) else {
            return nil
        }

        return LookupResult(
            query: originalQuery,
            definition: entry.lookupResultDefinition,
            lookupTerm: entry.term,
            sourceName: entry.sourceName
        )
    }
}

public enum WordFormGenerator {
    public static func candidates(for query: String) -> [String] {
        let word = normalize(query)
        guard isUsefulLexiconWord(word),
              !word.contains(" ") else {
            return []
        }

        var candidates: [String] = []
        appendLemmaCandidate(for: word, to: &candidates)
        appendSuffixCandidates(for: word, to: &candidates)

        var seen = Set<String>()
        return candidates.filter { candidate in
            candidate != word
                && isUsefulLexiconWord(candidate)
                && seen.insert(candidate).inserted
        }
    }

    private static func appendLemmaCandidate(for word: String, to candidates: inout [String]) {
        let tagger = NLTagger(tagSchemes: [.lemma])
        tagger.string = word

        let start = word.startIndex
        if let lemma = tagger.tag(at: start, unit: .word, scheme: .lemma).0?.rawValue {
            candidates.append(normalize(lemma))
        }
    }

    private static func appendSuffixCandidates(for word: String, to candidates: inout [String]) {
        if word.hasSuffix("ies"), word.count > 4 {
            candidates.append(String(word.dropLast(3)) + "y")
        }

        if word.hasSuffix("ves"), word.count > 4 {
            candidates.append(String(word.dropLast(3)) + "f")
            candidates.append(String(word.dropLast(3)) + "fe")
        }

        if word.hasSuffix("es"), word.count > 3 {
            let stem = String(word.dropLast(2))
            candidates.append(stem)
        }

        if word.hasSuffix("s"), word.count > 3, !word.hasSuffix("ss") {
            candidates.append(String(word.dropLast()))
        }

        if word.hasSuffix("ing"), word.count > 5 {
            appendInflectionStem(String(word.dropLast(3)), to: &candidates)
            candidates.append(String(word.dropLast(3)) + "e")
        }

        if word.hasSuffix("ed"), word.count > 4 {
            appendInflectionStem(String(word.dropLast(2)), to: &candidates)
            candidates.append(String(word.dropLast(1)))
        }
    }

    private static func appendInflectionStem(_ stem: String, to candidates: inout [String]) {
        candidates.append(stem)

        guard stem.count >= 3,
              let last = stem.last else {
            return
        }

        let withoutLast = String(stem.dropLast())
        if withoutLast.last == last {
            candidates.append(withoutLast)
        }
    }

    private static func normalize(_ word: String) -> String {
        word
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX"))
            .lowercased()
    }
}

private func isUsefulLexiconWord(_ word: String) -> Bool {
    guard !word.isEmpty,
          word.count <= 48 else {
        return false
    }

    var hasLetter = false
    for scalar in word.unicodeScalars {
        if ("a"..."z").contains(scalar) {
            hasLetter = true
            continue
        }

        if scalar == "-" || scalar == "'" {
            continue
        }

        return false
    }

    return hasLetter
}

private func limitedEditDistance(_ left: String, _ right: String, limit: Int) -> Int? {
    let leftCharacters = Array(left)
    let rightCharacters = Array(right)

    guard abs(leftCharacters.count - rightCharacters.count) <= limit else {
        return nil
    }

    var previous = Array(0...rightCharacters.count)
    var current = Array(repeating: 0, count: rightCharacters.count + 1)

    for leftIndex in 1...leftCharacters.count {
        current[0] = leftIndex
        var rowMinimum = current[0]

        for rightIndex in 1...rightCharacters.count {
            let substitutionCost = leftCharacters[leftIndex - 1] == rightCharacters[rightIndex - 1] ? 0 : 1
            current[rightIndex] = min(
                previous[rightIndex] + 1,
                current[rightIndex - 1] + 1,
                previous[rightIndex - 1] + substitutionCost
            )
            rowMinimum = min(rowMinimum, current[rightIndex])
        }

        if rowMinimum > limit {
            return nil
        }

        swap(&previous, &current)
    }

    let distance = previous[rightCharacters.count]
    return distance <= limit ? distance : nil
}
