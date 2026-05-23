import Testing
@testable import RightClickVocabTeacherCore

@Suite("TextNormalizer")
struct TextNormalizerTests {
    @Test("trims whitespace and outer punctuation while preserving case")
    func trimsWhitespaceAndOuterPunctuation() throws {
        let input = try TextNormalizer.normalizeSelection("  “Apple!”  ")

        #expect(input.originalSelection == "  “Apple!”  ")
        #expect(input.query == "Apple")
    }

    @Test("collapses whitespace in short phrases")
    func collapsesWhitespaceInShortPhrases() throws {
        let input = try TextNormalizer.normalizeSelection("\nlook   up\tword\n")

        #expect(input.query == "look up word")
    }

    @Test("rejects empty selections")
    func rejectsEmptySelections() {
        #expect(throws: TextNormalizationError.emptySelection) {
            try TextNormalizer.normalizeSelection("   ...  ")
        }
    }

    @Test("rejects overlong selections")
    func rejectsOverlongSelections() {
        let longText = String(repeating: "a", count: TextNormalizer.maxCharacters + 1)

        #expect(throws: TextNormalizationError.tooLong(maxCharacters: TextNormalizer.maxCharacters)) {
            try TextNormalizer.normalizeSelection(longText)
        }
    }

    @Test("rejects selections with too many words")
    func rejectsTooManyWords() {
        #expect(throws: TextNormalizationError.tooManyWords(maxWords: TextNormalizer.maxWords)) {
            try TextNormalizer.normalizeSelection("one two three four five six seven")
        }
    }

    @Test("rejects obviously non-English selections")
    func rejectsObviouslyNonEnglishSelections() {
        #expect(throws: TextNormalizationError.unsupportedCharacters) {
            try TextNormalizer.normalizeSelection("苹果")
        }
    }
}
