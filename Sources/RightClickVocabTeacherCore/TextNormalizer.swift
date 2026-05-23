import Foundation

public struct LookupInput: Equatable, Sendable {
    public let originalSelection: String
    public let query: String

    public init(originalSelection: String, query: String) {
        self.originalSelection = originalSelection
        self.query = query
    }
}

public enum TextNormalizationError: Error, Equatable, LocalizedError, Sendable {
    case emptySelection
    case tooLong(maxCharacters: Int)
    case tooManyWords(maxWords: Int)
    case unsupportedCharacters

    public var errorDescription: String? {
        switch self {
        case .emptySelection:
            "没有选中可查询的英文单词。"
        case .tooLong(let maxCharacters):
            "选中文本太长，请选择不超过 \(maxCharacters) 个字符的单词或短语。"
        case .tooManyWords(let maxWords):
            "选中的词太多，请选择不超过 \(maxWords) 个英文词。"
        case .unsupportedCharacters:
            "选中文本不像英文单词或短语。"
        }
    }
}

public enum TextNormalizer {
    public static let maxCharacters = 80
    public static let maxWords = 6

    public static func normalizeSelection(_ selection: String) throws -> LookupInput {
        let outerTrimmed = trimOuterNoise(from: selection)
        let query = outerTrimmed
            .split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")

        guard !query.isEmpty else {
            throw TextNormalizationError.emptySelection
        }

        guard query.count <= maxCharacters else {
            throw TextNormalizationError.tooLong(maxCharacters: maxCharacters)
        }

        let words = query.split(separator: " ")
        guard words.count <= maxWords else {
            throw TextNormalizationError.tooManyWords(maxWords: maxWords)
        }

        guard looksLikeEnglishWordOrPhrase(query) else {
            throw TextNormalizationError.unsupportedCharacters
        }

        return LookupInput(originalSelection: selection, query: query)
    }

    private static func trimOuterNoise(from text: String) -> String {
        let scalars = Array(text.unicodeScalars)
        var start = scalars.startIndex
        var end = scalars.endIndex

        while start < end, isOuterNoise(scalars[start]) {
            start = scalars.index(after: start)
        }

        while start < end {
            let previous = scalars.index(before: end)
            guard isOuterNoise(scalars[previous]) else {
                break
            }
            end = previous
        }

        return String(String.UnicodeScalarView(scalars[start..<end]))
    }

    private static func isOuterNoise(_ scalar: UnicodeScalar) -> Bool {
        CharacterSet.whitespacesAndNewlines.contains(scalar)
            || CharacterSet.punctuationCharacters.contains(scalar)
            || CharacterSet.symbols.contains(scalar)
            || scalar == "“"
            || scalar == "”"
            || scalar == "‘"
            || scalar == "’"
    }

    private static func looksLikeEnglishWordOrPhrase(_ text: String) -> Bool {
        var hasASCIIEnglishLetter = false

        for scalar in text.unicodeScalars {
            if isASCIIEnglishLetter(scalar) {
                hasASCIIEnglishLetter = true
                continue
            }

            if isDisallowedNonLatinScript(scalar) {
                return false
            }

            if CharacterSet.letters.contains(scalar) {
                continue
            }

            if CharacterSet.whitespacesAndNewlines.contains(scalar)
                || scalar == "'"
                || scalar == "’"
                || scalar == "-"
                || scalar == "‐"
                || scalar == "‑" {
                continue
            }

            return false
        }

        return hasASCIIEnglishLetter
    }

    private static func isASCIIEnglishLetter(_ scalar: UnicodeScalar) -> Bool {
        ("A"..."Z").contains(scalar) || ("a"..."z").contains(scalar)
    }

    private static func isDisallowedNonLatinScript(_ scalar: UnicodeScalar) -> Bool {
        switch scalar.value {
        case 0x0370...0x03FF, // Greek
             0x0400...0x052F, // Cyrillic
             0x0590...0x05FF, // Hebrew
             0x0600...0x06FF, // Arabic
             0x3040...0x30FF, // Hiragana and Katakana
             0x3400...0x4DBF, // CJK extension A
             0x4E00...0x9FFF, // CJK unified ideographs
             0xAC00...0xD7AF: // Hangul syllables
            return true
        default:
            return false
        }
    }
}
