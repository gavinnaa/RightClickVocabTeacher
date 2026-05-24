import Foundation

public enum LookupURLParserError: Error, Equatable, LocalizedError, Sendable {
    case invalidScheme
    case unsupportedAction
    case missingText

    public var errorDescription: String? {
        switch self {
        case .invalidScheme:
            "浏览器调用地址不是 RightClickVocabTeacher 支持的协议。"
        case .unsupportedAction:
            "浏览器调用地址不是查词操作。"
        case .missingText:
            "浏览器没有传入要查询的英文单词。"
        }
    }
}

public enum LookupURLParser {
    public static let scheme = "rightclickvocabteacher"
    public static let action = "lookup"

    public static func selectionText(from url: URL) throws -> String {
        guard url.scheme?.lowercased() == scheme else {
            throw LookupURLParserError.invalidScheme
        }

        let actionName = url.host?.lowercased()
            ?? url.path.trimmingCharacters(in: CharacterSet(charactersIn: "/")).lowercased()

        guard actionName == action else {
            throw LookupURLParserError.unsupportedAction
        }

        let components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        let text = components?.queryItems?
            .first(where: { $0.name == "text" })?
            .value?
            .trimmingCharacters(in: .whitespacesAndNewlines)

        guard let text, !text.isEmpty else {
            throw LookupURLParserError.missingText
        }

        return text
    }
}
