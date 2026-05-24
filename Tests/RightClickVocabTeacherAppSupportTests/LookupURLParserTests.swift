import Foundation
import Testing
@testable import RightClickVocabTeacherAppSupport

@Suite("LookupURLParser")
struct LookupURLParserTests {
    @Test("parses lookup URLs with selected text")
    func parsesLookupURLsWithSelectedText() throws {
        let url = try #require(URL(string: "rightclickvocabteacher://lookup?text=hello%20world"))

        let selection = try LookupURLParser.selectionText(from: url)

        #expect(selection == "hello world")
    }

    @Test("rejects URLs with the wrong scheme")
    func rejectsWrongScheme() throws {
        let url = try #require(URL(string: "https://lookup?text=apple"))

        #expect(throws: LookupURLParserError.invalidScheme) {
            try LookupURLParser.selectionText(from: url)
        }
    }

    @Test("rejects URLs without text")
    func rejectsURLsWithoutText() throws {
        let url = try #require(URL(string: "rightclickvocabteacher://lookup"))

        #expect(throws: LookupURLParserError.missingText) {
            try LookupURLParser.selectionText(from: url)
        }
    }

    @Test("rejects blank text")
    func rejectsBlankText() throws {
        let url = try #require(URL(string: "rightclickvocabteacher://lookup?text=%20%20"))

        #expect(throws: LookupURLParserError.missingText) {
            try LookupURLParser.selectionText(from: url)
        }
    }
}
