import AppKit
import RightClickVocabTeacherAppSupport
import RightClickVocabTeacherCore

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var serviceProvider: VocabularyServiceProvider?
    private var lookupCoordinator: LookupCoordinator?
    private var resultWindowController: ResultWindowController?
    private var speechService: SpeechService?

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
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }
}
