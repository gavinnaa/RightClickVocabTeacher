import Foundation
import CoreServices

public struct LookupResult: Equatable, Sendable {
    public let query: String
    public let lookupTerm: String
    public let definition: String
    public let sourceName: String

    public init(
        query: String,
        definition: String,
        lookupTerm: String? = nil,
        sourceName: String = "系统词典"
    ) {
        self.query = query
        self.lookupTerm = lookupTerm ?? query
        self.definition = definition
        self.sourceName = sourceName
    }
}

public enum LookupError: Error, Equatable, LocalizedError, Sendable {
    case noDefinition(String)
    case noDefinitionWithSuggestions(query: String, suggestions: [LookupSuggestion])
    case dictionaryUnavailable(String)

    public var errorDescription: String? {
        switch self {
        case .noDefinition(let query):
            "系统词典没有找到“\(query)”的释义。"
        case .noDefinitionWithSuggestions(let query, let suggestions):
            if suggestions.isEmpty {
                "系统词典没有找到“\(query)”的释义，也没有找到足够相近的候选词。"
            } else {
                "系统词典没有找到“\(query)”的释义。可以试试下面的相近词。"
            }
        case .dictionaryUnavailable(let reason):
            "系统词典暂时不可用：\(reason)"
        }
    }
}

public protocol DictionaryLooking: Sendable {
    func lookup(_ input: LookupInput) throws -> LookupResult
}

public struct DictionaryLookup: DictionaryLooking {
    public init() {}

    public func lookup(_ input: LookupInput) throws -> LookupResult {
        let query = input.query as CFString
        let range = CFRange(location: 0, length: CFStringGetLength(query))

        guard let unmanagedDefinition = DCSCopyTextDefinition(nil, query, range) else {
            throw LookupError.noDefinition(input.query)
        }

        let definition = (unmanagedDefinition.takeRetainedValue() as String)
            .trimmingCharacters(in: .whitespacesAndNewlines)

        guard !definition.isEmpty else {
            throw LookupError.noDefinition(input.query)
        }

        return LookupResult(query: input.query, definition: definition)
    }
}
