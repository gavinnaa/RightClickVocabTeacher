import AppKit
import Foundation
import RightClickVocabTeacherCore

@MainActor public final class LookupCoordinator: SelectionLookupHandling {
    private let dictionaryLookup: any DictionaryLooking
    private let speechService: SpeechServicing
    private let resultWindowController: ResultWindowController

    public init(
        dictionaryLookup: any DictionaryLooking,
        speechService: SpeechServicing,
        resultWindowController: ResultWindowController
    ) {
        self.dictionaryLookup = dictionaryLookup
        self.speechService = speechService
        self.resultWindowController = resultWindowController
    }

    public func handleSelection(_ selectedText: String) {
        do {
            let input = try TextNormalizer.normalizeSelection(selectedText)
            let result = try dictionaryLookup.lookup(input)
            resultWindowController.showSuccess(
                query: result.query,
                definition: result.definition,
                speakAction: { [speechService] query in
                    speechService.speak(query)
                }
            )
            speechService.speak(result.query)
        } catch {
            resultWindowController.showFailure(
                title: "无法查词",
                message: userFacingMessage(for: error)
            )
            NSSound.beep()
        }
    }

    private func userFacingMessage(for error: Error) -> String {
        if let localizedError = error as? LocalizedError,
           let description = localizedError.errorDescription {
            return description
        }

        return "处理选中文本时发生未知错误。"
    }
}
