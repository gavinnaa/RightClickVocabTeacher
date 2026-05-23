import AppKit
import Foundation

@MainActor public protocol SelectionLookupHandling: AnyObject {
    func handleSelection(_ selectedText: String)
}

@MainActor public final class VocabularyServiceProvider: NSObject {
    private weak var handler: SelectionLookupHandling?

    public init(handler: SelectionLookupHandling) {
        self.handler = handler
        super.init()
    }

    @objc public func lookupSelectedText(
        _ pasteboard: NSPasteboard,
        userData: String?,
        error: AutoreleasingUnsafeMutablePointer<NSString?>
    ) {
        guard let selectedText = pasteboard.string(forType: .string), !selectedText.isEmpty else {
            error.pointee = "没有收到选中的文本。" as NSString
            return
        }

        handler?.handleSelection(selectedText)
    }
}
