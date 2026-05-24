import AppKit
import Carbon
import RightClickVocabTeacherAppSupport
import RightClickVocabTeacherCore

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate {
    private var serviceProvider: VocabularyServiceProvider?
    private var lookupCoordinator: LookupCoordinator?
    private var resultWindowController: ResultWindowController?
    private var speechService: SpeechService?
    private var pendingSelections: [String] = []

    func applicationWillFinishLaunching(_ notification: Notification) {
        NSAppleEventManager.shared().setEventHandler(
            self,
            andSelector: #selector(handleGetURLEvent(_:withReplyEvent:)),
            forEventClass: AEEventClass(kInternetEventClass),
            andEventID: AEEventID(kAEGetURL)
        )
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)

        let windowController = ResultWindowController()
        let speechService = SpeechService()
        let coordinator = LookupCoordinator(
            dictionaryLookup: DictionaryLookup(),
            speechService: speechService,
            resultWindowController: windowController
        )
        let serviceProvider = VocabularyServiceProvider(handler: coordinator)

        self.resultWindowController = windowController
        self.speechService = speechService
        self.lookupCoordinator = coordinator
        self.serviceProvider = serviceProvider

        NSApp.servicesProvider = serviceProvider
        NSUpdateDynamicServices()

        let selections = pendingSelections
        pendingSelections.removeAll()
        selections.forEach { coordinator.handleSelection($0) }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    func applicationWillTerminate(_ notification: Notification) {
        NSAppleEventManager.shared().removeEventHandler(
            forEventClass: AEEventClass(kInternetEventClass),
            andEventID: AEEventID(kAEGetURL)
        )
    }

    @objc private func handleGetURLEvent(
        _ event: NSAppleEventDescriptor,
        withReplyEvent replyEvent: NSAppleEventDescriptor
    ) {
        guard let urlString = event.paramDescriptor(forKeyword: keyDirectObject)?.stringValue,
              let url = URL(string: urlString) else {
            resultWindowController?.showFailure(
                title: "无法查词",
                message: "浏览器没有传入有效的查词地址。"
            )
            return
        }

        do {
            let selection = try LookupURLParser.selectionText(from: url)
            if let lookupCoordinator {
                lookupCoordinator.handleSelection(selection)
            } else {
                pendingSelections.append(selection)
            }
        } catch {
            resultWindowController?.showFailure(
                title: "无法查词",
                message: userFacingMessage(for: error)
            )
        }
    }

    private func userFacingMessage(for error: Error) -> String {
        if let localizedError = error as? LocalizedError,
           let description = localizedError.errorDescription {
            return description
        }

        return "浏览器调用查词功能时发生未知错误。"
    }
}
