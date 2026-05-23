import Testing
@testable import RightClickVocabTeacherCore

@Suite("DictionaryLookup")
struct DictionaryLookupTests {
    @Test("returns a non-empty definition for a common English word")
    func returnsDefinitionForCommonEnglishWord() throws {
        let input = try TextNormalizer.normalizeSelection("apple")

        let result = try DictionaryLookup().lookup(input)

        #expect(result.query == "apple")
        #expect(!result.definition.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
    }

    @Test("returns noDefinition for a fabricated word")
    func returnsNoDefinitionForFabricatedWord() throws {
        let input = try TextNormalizer.normalizeSelection("zzzxqvnotawordzzxqv")

        #expect(throws: LookupError.noDefinition("zzzxqvnotawordzzxqv")) {
            try DictionaryLookup().lookup(input)
        }
    }
}
