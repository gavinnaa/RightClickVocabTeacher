import AppKit
import Testing
@testable import RightClickVocabTeacherAppSupport

@Suite("VocabularyServiceProvider")
@MainActor
struct VocabularyServiceProviderTests {
    @Test("reads selected string from service pasteboard")
    func readsSelectedStringFromServicePasteboard() {
        let handler = SpySelectionHandler()
        let provider = VocabularyServiceProvider(handler: handler)
        let pasteboard = NSPasteboard(name: NSPasteboard.Name("RightClickVocabTeacherTests.\(UUID().uuidString)"))
        pasteboard.clearContents()
        pasteboard.setString("apple", forType: .string)
        var error: NSString?

        provider.lookupSelectedText(pasteboard, userData: nil, error: &error)

        #expect(handler.receivedSelections == ["apple"])
        #expect(error == nil)
    }

    @Test("sets an error when pasteboard has no string")
    func setsErrorWhenPasteboardHasNoString() {
        let handler = SpySelectionHandler()
        let provider = VocabularyServiceProvider(handler: handler)
        let pasteboard = NSPasteboard(name: NSPasteboard.Name("RightClickVocabTeacherTests.\(UUID().uuidString)"))
        pasteboard.clearContents()
        var error: NSString?

        provider.lookupSelectedText(pasteboard, userData: nil, error: &error)

        #expect(handler.receivedSelections.isEmpty)
        #expect(error != nil)
    }
}

@MainActor private final class SpySelectionHandler: SelectionLookupHandling {
    var receivedSelections: [String] = []

    func handleSelection(_ selectedText: String) {
        receivedSelections.append(selectedText)
    }
}
