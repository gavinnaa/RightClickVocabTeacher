import Foundation
import Testing
@testable import RightClickVocabTeacherCore

@Suite("LookupEngine")
struct LookupEngineTests {
    @Test("generates conservative word form candidates")
    func generatesWordFormCandidates() {
        #expect(WordFormGenerator.candidates(for: "patients").contains("patient"))
        #expect(WordFormGenerator.candidates(for: "studies").contains("study"))
        #expect(WordFormGenerator.candidates(for: "running").contains("run"))
        #expect(WordFormGenerator.candidates(for: "boxes").contains("box"))
    }

    @Test("falls back to a headword definition while preserving original query")
    func fallsBackToHeadwordDefinition() throws {
        let engine = LookupEngine(
            dictionaryLookup: FakeDictionary(definitions: ["patient": "A person receiving medical care."]),
            suggestionProvider: LocalSuggestionProvider(
                lexiconProvider: StaticLexiconProvider(words: ["patient", "patients"])
            )
        )
        let input = try TextNormalizer.normalizeSelection("patients")

        let result = try engine.lookup(input, history: [])

        #expect(result.query == "patients")
        #expect(result.lookupTerm == "patient")
        #expect(result.definition == "A person receiving medical care.")
    }

    @Test("returns suggestions when no definition is found")
    func returnsSuggestionsWhenNoDefinitionIsFound() throws {
        let engine = LookupEngine(
            dictionaryLookup: FakeDictionary(definitions: [:]),
            suggestionProvider: LocalSuggestionProvider(
                lexiconProvider: StaticLexiconProvider(words: ["patient", "patience", "pattern"])
            )
        )
        let input = try TextNormalizer.normalizeSelection("patints")

        do {
            _ = try engine.lookup(input, history: [])
            Issue.record("Expected lookup to fail with suggestions.")
        } catch LookupError.noDefinitionWithSuggestions(let query, let suggestions) {
            #expect(query == "patints")
            #expect(suggestions.map(\.term).contains("patient"))
        }
    }

    @Test("ranks history suggestions ahead of lexicon matches")
    func ranksHistorySuggestionsAheadOfLexiconMatches() {
        let provider = LocalSuggestionProvider(
            lexiconProvider: StaticLexiconProvider(words: ["patient", "patience", "pattern"])
        )

        let suggestions = provider.suggestions(
            for: "patints",
            history: ["patients"],
            limit: 3
        )

        #expect(suggestions.first?.term == "patients")
        #expect(suggestions.map(\.term).contains("patient"))
    }
}

@Suite("Online dictionary parsers")
struct OnlineDictionaryParserTests {
    @Test("parses Datamuse definitions")
    func parsesDatamuseDefinitions() throws {
        let data = Data("""
        [
          {
            "word": "patient",
            "defs": [
              "n\\tA person who requires medical care.",
              "adj\\tEnduring trying circumstances."
            ]
          }
        ]
        """.utf8)

        let entries = try DatamuseParser.entries(from: data)

        #expect(entries.first?.word == "patient")
        #expect(entries.first?.definition.contains("A person who requires medical care.") == true)
    }

    @Test("parses Free Dictionary definitions")
    func parsesFreeDictionaryDefinitions() throws {
        let data = Data("""
        [
          {
            "word": "patient",
            "meanings": [
              {
                "partOfSpeech": "noun",
                "definitions": [
                  {
                    "definition": "A person who receives treatment.",
                    "example": "The patient recovered."
                  }
                ]
              }
            ]
          }
        ]
        """.utf8)

        let entry = try #require(try FreeDictionaryParser.entry(from: data))

        #expect(entry.word == "patient")
        #expect(entry.definition.contains("noun. A person who receives treatment."))
        #expect(entry.definition.contains("Example: The patient recovered."))
    }

    @Test("parses Wiktionary OpenSearch results")
    func parsesWiktionaryOpenSearchResults() throws {
        let data = Data("""
        [
          "patints",
          ["patient", "patients"],
          ["English noun", "English plural"],
          ["https://en.wiktionary.org/wiki/patient", "https://en.wiktionary.org/wiki/patients"]
        ]
        """.utf8)

        let results = try WiktionaryOpenSearchParser.results(from: data)

        #expect(results.map(\.title) == ["patient", "patients"])
        #expect(results.first?.urlString == "https://en.wiktionary.org/wiki/patient")
    }
}

private struct FakeDictionary: DictionaryLooking {
    let definitions: [String: String]

    func lookup(_ input: LookupInput) throws -> LookupResult {
        let key = input.query.lowercased()
        guard let definition = definitions[key] else {
            throw LookupError.noDefinition(input.query)
        }

        return LookupResult(query: input.query, definition: definition)
    }
}

private struct StaticLexiconProvider: LexiconProviding {
    let entries: [String]

    init(words: [String]) {
        self.entries = words
    }

    func words() -> [String] {
        entries
    }
}
