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
            enhancedLexicon: EmptyEnhancedLexicon(),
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
            enhancedLexicon: EmptyEnhancedLexicon(),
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

    @Test("falls back to the enhanced local lexicon before suggestions")
    func fallsBackToEnhancedLocalLexicon() throws {
        let engine = LookupEngine(
            dictionaryLookup: FakeDictionary(definitions: [:]),
            enhancedLexicon: StaticEnhancedLexicon(entries: [
                EnhancedLexiconEntry(
                    term: "neuroplasticity",
                    partOfSpeech: "noun",
                    englishDefinition: "The brain's ability to reorganize neural connections.",
                    chineseDefinition: "神经可塑性。"
                )
            ]),
            suggestionProvider: LocalSuggestionProvider(
                lexiconProvider: StaticLexiconProvider(words: ["neuroplasticity"])
            )
        )
        let input = try TextNormalizer.normalizeSelection("neuroplasticity")

        let result = try engine.lookup(input, history: [])

        #expect(result.query == "neuroplasticity")
        #expect(result.lookupTerm == "neuroplasticity")
        #expect(result.sourceName == "内置增强词库")
        #expect(result.definition.contains("神经可塑性"))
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
    @Test("parses enhanced lexicon TSV entries")
    func parsesEnhancedLexiconTSVEntries() throws {
        let entries = BundledEnhancedLexicon.parseTSV("""
        # comment
        neuroplasticity	neural plasticity	noun	The brain can reorganize itself.	神经可塑性。	Practice changes the brain.	Test Source
        """)

        let entry = try #require(entries.first)

        #expect(entry.term == "neuroplasticity")
        #expect(entry.aliases == ["neural plasticity"])
        #expect(entry.partOfSpeech == "noun")
        #expect(entry.lookupResultDefinition.contains("Test Source"))
    }

    @Test("loads the bundled enhanced lexicon resource")
    func loadsBundledEnhancedLexiconResource() throws {
        let entry = try #require(BundledEnhancedLexicon().lookup("neuroplasticity"))

        #expect(entry.chineseDefinition.contains("神经可塑性"))
    }

    @Test("loads generated WordNet entries")
    func loadsGeneratedWordNetEntries() throws {
        let entry = try #require(BundledEnhancedLexicon().lookup("absquatulate"))

        #expect(entry.sourceName == "Princeton WordNet 3.0")
        #expect(entry.englishDefinition.contains("run away"))
    }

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

private struct EmptyEnhancedLexicon: EnhancedLexiconLooking {
    func lookup(_ query: String) -> EnhancedLexiconEntry? {
        nil
    }

    func words() -> [String] {
        []
    }
}

private struct StaticEnhancedLexicon: EnhancedLexiconLooking {
    let entriesByKey: [String: EnhancedLexiconEntry]

    init(entries: [EnhancedLexiconEntry]) {
        self.entriesByKey = Dictionary(uniqueKeysWithValues: entries.map { entry in
            (entry.term, entry)
        })
    }

    func lookup(_ query: String) -> EnhancedLexiconEntry? {
        entriesByKey[query.lowercased()]
    }

    func words() -> [String] {
        Array(entriesByKey.keys)
    }
}
