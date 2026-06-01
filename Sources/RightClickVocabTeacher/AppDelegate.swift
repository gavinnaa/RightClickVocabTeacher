import AppKit
@preconcurrency import ApplicationServices
import Carbon
import RightClickVocabTeacherAppSupport
import RightClickVocabTeacherCore

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate {
    private static let lookupHotKeySignature = OSType(0x4342414E)
    private static let lookupHotKeyID = UInt32(1)

    private var serviceProvider: VocabularyServiceProvider?
    private var lookupCoordinator: LookupCoordinator?
    private var resultWindowController: ResultWindowController?
    private var vocabularyStore: VocabularyStore?
    private var vocabularyWindowController: VocabularyWindowController?
    private var reviewWindowController: ReviewWindowController?
    private var shortcutSettingsWindowController: ShortcutSettingsWindowController?
    private var speechService: SpeechService?
    private var statusItem: NSStatusItem?
    private var shortcutMenuItem: NSMenuItem?
    private var lookupShortcut = KeyboardShortcut.load()
    private var hotKeyRegistrationMessage = ""
    private var lastShortcutDiagnosticMessage = "暂无快捷键事件。"
    private let shortcutDiagnostics = ShortcutDiagnostics()
    private var hotKeyRef: EventHotKeyRef?
    private var hotKeyEventHandler: EventHandlerRef?
    private var globalKeyMonitor: Any?
    private var lastShortcutTriggerAt: Date?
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
        NSApp.setActivationPolicy(.regular)

        let windowController = ResultWindowController()
        let speechService = SpeechService()
        let vocabularyStore = VocabularyStore()
        let enhancedLexicon = BundledEnhancedLexicon()
        let suggestionProvider = LocalSuggestionProvider(
            lexiconProvider: CompositeLexiconProvider([
                SystemLexiconProvider(),
                enhancedLexicon
            ])
        )
        let lookupEngine = LookupEngine(
            dictionaryLookup: DictionaryLookup(),
            enhancedLexicon: enhancedLexicon,
            suggestionProvider: suggestionProvider
        )
        let onlineLookup = OnlineDictionaryLookup()
        let reviewWindowController = ReviewWindowController(
            store: vocabularyStore,
            speechService: speechService
        )
        let vocabularyWindowController = VocabularyWindowController(
            store: vocabularyStore,
            lookupAction: { [weak self] query in
                self?.lookupCoordinator?.handleSelection(query)
            },
            suggestionsProvider: { [weak vocabularyStore] query in
                lookupEngine.suggestions(
                    for: query,
                    history: vocabularyStore?.allEntries().map(\.query) ?? [],
                    limit: 8
                )
            },
            startReviewAction: { [weak reviewWindowController] in
                reviewWindowController?.startReview()
            },
            openSettingsAction: { [weak self] in
                self?.openShortcutSettings()
            }
        )
        let coordinator = LookupCoordinator(
            lookupEngine: lookupEngine,
            onlineLookup: onlineLookup,
            speechService: speechService,
            resultWindowController: windowController,
            vocabularyStore: vocabularyStore,
            openVocabularyAction: { [weak vocabularyWindowController] in
                vocabularyWindowController?.showVocabulary()
            },
            startReviewAction: { [weak reviewWindowController] in
                reviewWindowController?.startReview()
            },
            shouldAutoSpeak: {
                AppPreferences.autoSpeakOnLookup()
            },
            shouldAllowOnlineLookup: {
                AppPreferences.onlineFallbackEnabled()
            }
        )
        let serviceProvider = VocabularyServiceProvider(handler: coordinator)

        self.resultWindowController = windowController
        self.vocabularyStore = vocabularyStore
        self.vocabularyWindowController = vocabularyWindowController
        self.reviewWindowController = reviewWindowController
        self.speechService = speechService
        self.lookupCoordinator = coordinator
        self.serviceProvider = serviceProvider

        NSApp.servicesProvider = serviceProvider
        NSUpdateDynamicServices()
        logShortcutDiagnostic("App launched. Accessibility trusted: \(hasAccessibilityPermission()). Shortcut: \(lookupShortcut.displayText).")
        configureMainMenu()
        configureStatusItem()
        configureGlobalLookupShortcut()

        let selections = pendingSelections
        pendingSelections.removeAll()
        if selections.isEmpty {
            showMainWindow()
        } else {
            selections.forEach { coordinator.handleSelection($0) }
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag {
            showMainWindow()
        }

        return true
    }

    func applicationWillTerminate(_ notification: Notification) {
        NSAppleEventManager.shared().removeEventHandler(
            forEventClass: AEEventClass(kInternetEventClass),
            andEventID: AEEventID(kAEGetURL)
        )

        if let hotKeyRef {
            UnregisterEventHotKey(hotKeyRef)
        }

        if let hotKeyEventHandler {
            RemoveEventHandler(hotKeyEventHandler)
        }

        if let globalKeyMonitor {
            NSEvent.removeMonitor(globalKeyMonitor)
        }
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

    private func configureStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.button?.title = "词"
        item.button?.toolTip = "词闪"

        let menu = NSMenu()
        let shortcutItem = NSMenuItem(title: shortcutMenuTitle, action: #selector(lookupSelectedTextGlobally), keyEquivalent: "")
        shortcutItem.target = self
        menu.addItem(shortcutItem)
        shortcutMenuItem = shortcutItem

        let clipboardItem = NSMenuItem(title: "查剪贴板单词", action: #selector(lookupClipboardText), keyEquivalent: "")
        clipboardItem.target = self
        menu.addItem(clipboardItem)

        let settingsItem = NSMenuItem(title: "设置", action: #selector(openShortcutSettings), keyEquivalent: ",")
        settingsItem.target = self
        menu.addItem(settingsItem)

        let permissionItem = NSMenuItem(title: "打开辅助功能设置", action: #selector(openAccessibilitySettings), keyEquivalent: "")
        permissionItem.target = self
        menu.addItem(permissionItem)

        let diagnosticsItem = NSMenuItem(title: "打开诊断日志", action: #selector(openShortcutDiagnosticsLog), keyEquivalent: "")
        diagnosticsItem.target = self
        menu.addItem(diagnosticsItem)

        menu.addItem(.separator())

        let vocabularyItem = NSMenuItem(title: "打开主窗口", action: #selector(openVocabulary), keyEquivalent: "")
        vocabularyItem.target = self
        menu.addItem(vocabularyItem)

        let reviewItem = NSMenuItem(title: "开始考核", action: #selector(startReview), keyEquivalent: "")
        reviewItem.target = self
        menu.addItem(reviewItem)

        menu.addItem(.separator())

        let quitItem = NSMenuItem(title: "退出", action: #selector(quitApplication), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)

        item.menu = menu
        statusItem = item
    }

    private func configureMainMenu() {
        let mainMenu = NSMenu()

        let appMenuItem = NSMenuItem()
        let appMenu = NSMenu(title: "词闪")

        let settingsItem = NSMenuItem(
            title: "设置...",
            action: #selector(openShortcutSettings),
            keyEquivalent: ","
        )
        settingsItem.target = self
        appMenu.addItem(settingsItem)
        appMenu.addItem(.separator())

        let hideItem = NSMenuItem(
            title: "隐藏词闪",
            action: #selector(NSApplication.hide(_:)),
            keyEquivalent: "h"
        )
        hideItem.target = NSApp
        appMenu.addItem(hideItem)

        let quitItem = NSMenuItem(
            title: "退出词闪",
            action: #selector(quitApplication),
            keyEquivalent: "q"
        )
        quitItem.target = self
        appMenu.addItem(quitItem)

        appMenuItem.submenu = appMenu
        mainMenu.addItem(appMenuItem)

        let windowMenuItem = NSMenuItem()
        let windowMenu = NSMenu(title: "窗口")
        let vocabularyItem = NSMenuItem(
            title: "打开主窗口",
            action: #selector(openVocabulary),
            keyEquivalent: ""
        )
        vocabularyItem.target = self
        windowMenu.addItem(vocabularyItem)

        let reviewItem = NSMenuItem(
            title: "开始考核",
            action: #selector(startReview),
            keyEquivalent: ""
        )
        reviewItem.target = self
        windowMenu.addItem(reviewItem)

        windowMenuItem.submenu = windowMenu
        mainMenu.addItem(windowMenuItem)

        NSApp.mainMenu = mainMenu
    }

    private var shortcutMenuTitle: String {
        "查当前选中文本  \(lookupShortcut.displayText)"
    }

    private func configureGlobalLookupShortcut() {
        logShortcutDiagnostic("Configuring global shortcut \(lookupShortcut.displayText).")
        installHotKeyEventHandlerIfNeeded()
        registerLookupHotKey()
        installGlobalShortcutMonitor()
    }

    private func installHotKeyEventHandlerIfNeeded() {
        guard hotKeyEventHandler == nil else {
            return
        }

        var eventType = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )

        let userData = Unmanaged.passUnretained(self).toOpaque()
        InstallEventHandler(
            GetApplicationEventTarget(),
            { _, event, userData in
                guard let event, let userData else {
                    return noErr
                }

                var hotKeyID = EventHotKeyID()
                let status = GetEventParameter(
                    event,
                    EventParamName(kEventParamDirectObject),
                    EventParamType(typeEventHotKeyID),
                    nil,
                    MemoryLayout<EventHotKeyID>.size,
                    nil,
                    &hotKeyID
                )

                guard status == noErr else {
                    return status
                }

                guard hotKeyID.signature == AppDelegate.lookupHotKeySignature,
                      hotKeyID.id == AppDelegate.lookupHotKeyID else {
                    return noErr
                }

                let appDelegate = Unmanaged<AppDelegate>
                    .fromOpaque(userData)
                    .takeUnretainedValue()

                Task { @MainActor in
                    appDelegate.handleGlobalShortcutTrigger(source: "Carbon")
                }

                return noErr
            },
            1,
            &eventType,
            userData,
            &hotKeyEventHandler
        )
    }

    private func registerLookupHotKey() {
        if let hotKeyRef {
            UnregisterEventHotKey(hotKeyRef)
            self.hotKeyRef = nil
        }

        let hotKeyID = EventHotKeyID(
            signature: Self.lookupHotKeySignature,
            id: Self.lookupHotKeyID
        )

        let hotKeyStatus = RegisterEventHotKey(
            lookupShortcut.keyCode,
            lookupShortcut.carbonModifiers,
            hotKeyID,
            GetApplicationEventTarget(),
            0,
            &hotKeyRef
        )

        guard hotKeyStatus == noErr else {
            hotKeyRegistrationMessage = "全局快捷键注册失败，错误码 \(hotKeyStatus)。这个组合可能被系统或其他应用占用，请在设置里换一个组合。"
            logShortcutDiagnostic("Carbon RegisterEventHotKey failed with status \(hotKeyStatus).")
            return
        }

        hotKeyRegistrationMessage = "全局快捷键已启用：\(lookupShortcut.displayText)。如果 Carbon 热键被系统拦截，辅助功能全局监听会作为备用路径。"
        logShortcutDiagnostic("Carbon RegisterEventHotKey succeeded for \(lookupShortcut.displayText).")
    }

    private func installGlobalShortcutMonitor() {
        if let globalKeyMonitor {
            NSEvent.removeMonitor(globalKeyMonitor)
            self.globalKeyMonitor = nil
        }

        globalKeyMonitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] event in
            Task { @MainActor in
                guard let self, self.lookupShortcut.matches(event: event) else {
                    return
                }

                self.logShortcutDiagnostic("NSEvent global monitor matched \(self.lookupShortcut.displayText).")
                self.handleGlobalShortcutTrigger(source: "NSEvent")
            }
        }
        logShortcutDiagnostic("NSEvent global monitor installed.")
    }

    private func handleGlobalShortcutTrigger(source: String) {
        let now = Date()
        if let lastShortcutTriggerAt,
           now.timeIntervalSince(lastShortcutTriggerAt) < 0.45 {
            logShortcutDiagnostic("Ignored duplicate shortcut trigger from \(source).")
            return
        }

        lastShortcutTriggerAt = now
        logShortcutDiagnostic("Shortcut triggered from \(source). Accessibility trusted: \(hasAccessibilityPermission()).")
        lookupSelectedTextGlobally()
    }

    private func hasAccessibilityPermission() -> Bool {
        AXIsProcessTrusted()
    }

    private func selectedTextFromFrontmostApplication(completion: @escaping @MainActor (SelectedTextResult) -> Void) {
        logShortcutDiagnostic("Reading selected text started.")
        if let selectedText = selectedTextFromAccessibility() {
            logShortcutDiagnostic("Accessibility selected text succeeded, length \(selectedText.count).")
            completion(.success(selectedText))
            return
        }

        guard hasAccessibilityPermission() else {
            logShortcutDiagnostic("Accessibility permission is not trusted.")
            completion(.permissionRequired)
            return
        }

        logShortcutDiagnostic("Accessibility selected text failed. Falling back to synthetic copy.")
        let pasteboard = NSPasteboard.general
        let snapshot = PasteboardSnapshot.capture(from: pasteboard)
        pasteboard.clearContents()

        postCopyShortcut {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) {
                let selectedText = pasteboard.string(forType: .string)?
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                snapshot.restore(to: pasteboard)
                if let selectedText, !selectedText.isEmpty {
                    self.logShortcutDiagnostic("Synthetic copy fallback succeeded, length \(selectedText.count).")
                    completion(.success(selectedText))
                } else {
                    self.logShortcutDiagnostic("Synthetic copy fallback returned empty text.")
                    completion(.empty)
                }
            }
        }
    }

    private func selectedTextFromAccessibility() -> String? {
        guard hasAccessibilityPermission() else {
            return nil
        }

        let elements = focusedAccessibilityElements()
        logShortcutDiagnostic("Accessibility focused elements count: \(elements.count).")
        for element in elements {
            if let selectedText = selectedText(from: element) {
                return selectedText
            }
        }

        return nil
    }

    private func focusedAccessibilityElements() -> [AXUIElement] {
        let systemWideElement = AXUIElementCreateSystemWide()
        var elements: [AXUIElement] = []

        if let focusedApplication = axElementAttribute(
            from: systemWideElement,
            attribute: kAXFocusedApplicationAttribute
        ) {
            logShortcutDiagnostic("Found focused application AX element.")
            if let focusedElement = axElementAttribute(
                from: focusedApplication,
                attribute: kAXFocusedUIElementAttribute
            ) {
                logShortcutDiagnostic("Found focused UI element from focused application.")
                elements.append(focusedElement)
            }
        }

        if let focusedElement = axElementAttribute(
            from: systemWideElement,
            attribute: kAXFocusedUIElementAttribute
        ) {
            logShortcutDiagnostic("Found system-wide focused UI element.")
            elements.append(focusedElement)
        }

        return elements
    }

    private func axElementAttribute(from element: AXUIElement, attribute: String) -> AXUIElement? {
        var focusedValue: CFTypeRef?
        let status = AXUIElementCopyAttributeValue(
            element,
            attribute as CFString,
            &focusedValue
        )

        guard status == .success,
              let focusedValue,
              CFGetTypeID(focusedValue) == AXUIElementGetTypeID() else {
            return nil
        }

        return (focusedValue as! AXUIElement)
    }

    private func selectedText(from element: AXUIElement) -> String? {
        var selectedTextValue: CFTypeRef?
        let selectedTextStatus = AXUIElementCopyAttributeValue(
            element,
            kAXSelectedTextAttribute as CFString,
            &selectedTextValue
        )

        if selectedTextStatus == .success,
           let selectedText = selectedTextValue as? String,
           let normalizedText = normalizedSelection(selectedText) {
            logShortcutDiagnostic("AXSelectedText succeeded.")
            return normalizedText
        }
        logShortcutDiagnostic("AXSelectedText failed or empty, status \(selectedTextStatus.rawValue).")

        var selectedRangeValue: CFTypeRef?
        let selectedRangeStatus = AXUIElementCopyAttributeValue(
            element,
            kAXSelectedTextRangeAttribute as CFString,
            &selectedRangeValue
        )

        guard selectedRangeStatus == .success,
              let selectedRangeValue,
              CFGetTypeID(selectedRangeValue) == AXValueGetTypeID() else {
            logShortcutDiagnostic("AXSelectedTextRange failed, status \(selectedRangeStatus.rawValue).")
            return nil
        }

        var rangedTextValue: CFTypeRef?
        let rangedTextStatus = AXUIElementCopyParameterizedAttributeValue(
            element,
            kAXStringForRangeParameterizedAttribute as CFString,
            selectedRangeValue,
            &rangedTextValue
        )

        guard rangedTextStatus == .success,
              let rangedText = rangedTextValue as? String else {
            logShortcutDiagnostic("AXStringForRange failed, status \(rangedTextStatus.rawValue).")
            return nil
        }

        logShortcutDiagnostic("AXStringForRange succeeded.")
        return normalizedSelection(rangedText)
    }

    private func normalizedSelection(_ text: String) -> String? {
        let trimmedText = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmedText.isEmpty ? nil : trimmedText
    }

    private func postCopyShortcut(completion: @escaping @MainActor () -> Void) {
        let source = CGEventSource(stateID: .combinedSessionState)
        let keyCode = CGKeyCode(kVK_ANSI_C)
        let keyDown = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: true)
        let keyUp = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: false)

        keyDown?.flags = .maskCommand
        keyUp?.flags = .maskCommand
        keyDown?.post(tap: .cghidEventTap)
        logShortcutDiagnostic("Posted synthetic Cmd+C keyDown.")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.06) {
            keyUp?.post(tap: .cghidEventTap)
            self.logShortcutDiagnostic("Posted synthetic Cmd+C keyUp.")
            completion()
        }
    }

    @objc private func openVocabulary() {
        showMainWindow()
    }

    @objc private func startReview() {
        reviewWindowController?.startReview()
    }

    @objc private func lookupSelectedTextGlobally() {
        selectedTextFromFrontmostApplication { [weak self] result in
            guard let self else {
                return
            }

            switch result {
            case .success(let selectedText):
                self.lookupCoordinator?.handleSelection(selectedText)
            case .empty:
                self.resultWindowController?.showFailure(
                    title: "没有读到选中文本",
                    message: "请先在任意应用里选中英文单词或短语，再按 \(self.lookupShortcut.displayText)。"
                )
            case .permissionRequired:
                self.resultWindowController?.showFailure(
                    title: "快捷键已触发，但缺少权限",
                    message: "词闪已经收到 \(self.lookupShortcut.displayText)，但 macOS 没允许它读取当前选中文本。请打开 词 > 设置，检查辅助功能权限；也可以直接在主窗口输入单词查词。"
                )
            }
        }
    }

    @objc private func lookupClipboardText() {
        guard let clipboardText = NSPasteboard.general.string(forType: .string)?
            .trimmingCharacters(in: .whitespacesAndNewlines),
              !clipboardText.isEmpty else {
            resultWindowController?.showFailure(
                title: "剪贴板没有文本",
                message: "请先复制一个英文单词或短语，再从菜单栏选择“查剪贴板单词”。"
            )
            return
        }

        lookupCoordinator?.handleSelection(clipboardText)
    }

    @objc private func openAccessibilitySettings() {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") else {
            return
        }

        NSWorkspace.shared.open(url)
    }

    @objc private func openShortcutSettings() {
        let settingsWindowController = shortcutSettingsWindowController
            ?? ShortcutSettingsWindowController(
                shortcut: lookupShortcut,
                isAutoSpeakEnabled: AppPreferences.autoSpeakOnLookup(),
                isOnlineFallbackEnabled: AppPreferences.onlineFallbackEnabled(),
                saveShortcutAction: { [weak self] shortcut in
                    guard let self else {
                        return
                    }

                    self.lookupShortcut = shortcut
                    shortcut.save()
                    self.shortcutMenuItem?.title = self.shortcutMenuTitle
                    self.registerLookupHotKey()
                },
                autoSpeakChangeAction: { isEnabled in
                    AppPreferences.setAutoSpeakOnLookup(isEnabled)
                },
                onlineFallbackChangeAction: { isEnabled in
                    AppPreferences.setOnlineFallbackEnabled(isEnabled)
                },
                permissionStatusProvider: { [weak self] in
                    self?.hasAccessibilityPermission() ?? AXIsProcessTrusted()
                },
                shortcutStatusProvider: { [weak self] in
                    self?.hotKeyRegistrationMessage ?? ""
                },
                diagnosticStatusProvider: { [weak self] in
                    self?.lastShortcutDiagnosticMessage ?? "暂无快捷键事件。"
                },
                openAccessibilityAction: { [weak self] in
                    self?.openAccessibilitySettings()
                },
                resetAccessibilityAction: { [weak self] in
                    self?.resetAccessibilityPermission()
                },
                openDiagnosticsAction: { [weak self] in
                    self?.openShortcutDiagnosticsLog()
                }
            )

        shortcutSettingsWindowController = settingsWindowController
        settingsWindowController.update(
            shortcut: lookupShortcut,
            isAutoSpeakEnabled: AppPreferences.autoSpeakOnLookup(),
            isOnlineFallbackEnabled: AppPreferences.onlineFallbackEnabled()
        )
        settingsWindowController.showSettings()
    }

    private func showMainWindow() {
        vocabularyWindowController?.showVocabulary()
    }

    @objc private func quitApplication() {
        NSApp.terminate(nil)
    }

    private func resetAccessibilityPermission() {
        logShortcutDiagnostic("Resetting Accessibility permission with tccutil.")
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/bin/tccutil")
        task.arguments = [
            "reset",
            "Accessibility",
            "com.baiyekun.RightClickVocabTeacher"
        ]

        try? task.run()
        task.waitUntilExit()
        logShortcutDiagnostic("tccutil reset finished with status \(task.terminationStatus).")
        openAccessibilitySettings()
    }

    @objc private func openShortcutDiagnosticsLog() {
        let logURL = shortcutDiagnostics.ensureLogFileExists()
        NSWorkspace.shared.open(logURL)
    }

    private func logShortcutDiagnostic(_ message: String) {
        lastShortcutDiagnosticMessage = message
        shortcutDiagnostics.log(message)
    }
}

private enum AppPreferences {
    private static let autoSpeakOnLookupKey = "AutoSpeakOnLookup"
    private static let onlineFallbackEnabledKey = "OnlineFallbackEnabled"

    static func autoSpeakOnLookup(userDefaults: UserDefaults = .standard) -> Bool {
        guard userDefaults.object(forKey: autoSpeakOnLookupKey) != nil else {
            return true
        }

        return userDefaults.bool(forKey: autoSpeakOnLookupKey)
    }

    static func setAutoSpeakOnLookup(
        _ isEnabled: Bool,
        userDefaults: UserDefaults = .standard
    ) {
        userDefaults.set(isEnabled, forKey: autoSpeakOnLookupKey)
    }

    static func onlineFallbackEnabled(userDefaults: UserDefaults = .standard) -> Bool {
        guard userDefaults.object(forKey: onlineFallbackEnabledKey) != nil else {
            return true
        }

        return userDefaults.bool(forKey: onlineFallbackEnabledKey)
    }

    static func setOnlineFallbackEnabled(
        _ isEnabled: Bool,
        userDefaults: UserDefaults = .standard
    ) {
        userDefaults.set(isEnabled, forKey: onlineFallbackEnabledKey)
    }
}

private final class ShortcutDiagnostics {
    private let logURL: URL
    private let timestampFormatter = ISO8601DateFormatter()

    init(fileManager: FileManager = .default) {
        let supportDirectory = fileManager.urls(
            for: .applicationSupportDirectory,
            in: .userDomainMask
        ).first ?? fileManager.homeDirectoryForCurrentUser

        let directory = supportDirectory.appendingPathComponent(
            "RightClickVocabTeacher",
            isDirectory: true
        )
        try? fileManager.createDirectory(
            at: directory,
            withIntermediateDirectories: true
        )
        self.logURL = directory.appendingPathComponent("shortcut-diagnostics.log")
    }

    func ensureLogFileExists() -> URL {
        let fileManager = FileManager.default
        if !fileManager.fileExists(atPath: logURL.path) {
            fileManager.createFile(atPath: logURL.path, contents: nil)
        }
        return logURL
    }

    func log(_ message: String) {
        let line = "[\(timestampFormatter.string(from: Date()))] \(message)\n"
        guard let data = line.data(using: .utf8) else {
            return
        }

        _ = ensureLogFileExists()
        guard let fileHandle = try? FileHandle(forWritingTo: logURL) else {
            return
        }

        defer {
            try? fileHandle.close()
        }

        do {
            try fileHandle.seekToEnd()
            try fileHandle.write(contentsOf: data)
        } catch {
            return
        }
    }
}

private struct KeyboardShortcut: Codable, Equatable {
    static let storageKey = "LookupKeyboardShortcut"
    static let defaultShortcut = KeyboardShortcut(
        keyCode: UInt32(kVK_ANSI_L),
        carbonModifiers: UInt32(optionKey),
        displayText: "⌥L"
    )
    static let legacyDefaultShortcut = KeyboardShortcut(
        keyCode: UInt32(kVK_ANSI_L),
        carbonModifiers: UInt32(controlKey),
        displayText: "⌃L"
    )

    let keyCode: UInt32
    let carbonModifiers: UInt32
    let displayText: String

    init(keyCode: UInt32, carbonModifiers: UInt32, displayText: String) {
        self.keyCode = keyCode
        self.carbonModifiers = carbonModifiers
        self.displayText = displayText
    }

    init?(event: NSEvent) {
        let modifiers = Self.carbonModifiers(from: event.modifierFlags)
        guard modifiers != 0,
              let keyText = Self.keyText(from: event) else {
            return nil
        }

        self.keyCode = UInt32(event.keyCode)
        self.carbonModifiers = modifiers
        self.displayText = Self.modifierSymbols(for: modifiers) + keyText
    }

    static func load(userDefaults: UserDefaults = .standard) -> KeyboardShortcut {
        guard let data = userDefaults.data(forKey: storageKey),
              let shortcut = try? JSONDecoder().decode(KeyboardShortcut.self, from: data) else {
            return defaultShortcut
        }

        if shortcut == legacyDefaultShortcut {
            return defaultShortcut
        }

        return shortcut
    }

    func save(userDefaults: UserDefaults = .standard) {
        guard let data = try? JSONEncoder().encode(self) else {
            return
        }

        userDefaults.set(data, forKey: Self.storageKey)
    }

    func matches(event: NSEvent) -> Bool {
        UInt32(event.keyCode) == keyCode
            && Self.carbonModifiers(from: event.modifierFlags) == carbonModifiers
    }

    private static func carbonModifiers(from flags: NSEvent.ModifierFlags) -> UInt32 {
        var modifiers: UInt32 = 0
        if flags.contains(.control) {
            modifiers |= UInt32(controlKey)
        }
        if flags.contains(.option) {
            modifiers |= UInt32(optionKey)
        }
        if flags.contains(.command) {
            modifiers |= UInt32(cmdKey)
        }
        if flags.contains(.shift) {
            modifiers |= UInt32(shiftKey)
        }
        return modifiers
    }

    private static func modifierSymbols(for carbonModifiers: UInt32) -> String {
        var symbols = ""
        if carbonModifiers & UInt32(controlKey) != 0 {
            symbols += "⌃"
        }
        if carbonModifiers & UInt32(optionKey) != 0 {
            symbols += "⌥"
        }
        if carbonModifiers & UInt32(shiftKey) != 0 {
            symbols += "⇧"
        }
        if carbonModifiers & UInt32(cmdKey) != 0 {
            symbols += "⌘"
        }
        return symbols
    }

    private static func keyText(from event: NSEvent) -> String? {
        if let characters = event.charactersIgnoringModifiers,
           let character = characters.first,
           !character.isWhitespace,
           !character.isNewline {
            return String(character).uppercased()
        }

        switch Int(event.keyCode) {
        case kVK_Space:
            return "Space"
        case kVK_Return:
            return "Return"
        case kVK_Tab:
            return "Tab"
        case kVK_Escape:
            return "Esc"
        default:
            return nil
        }
    }
}

@MainActor private final class ShortcutSettingsWindowController: NSWindowController, NSWindowDelegate {
    private let shortcutField = NSTextField(labelWithString: "")
    private let statusField = NSTextField(labelWithString: "")
    private let autoSpeakButton = NSButton(checkboxWithTitle: "查词后自动朗读", target: nil, action: nil)
    private let onlineFallbackButton = NSButton(checkboxWithTitle: "允许在线补查（点击后会把当前查询词发送到在线词源）", target: nil, action: nil)
    private let permissionStatusField = NSTextField(labelWithString: "")
    private let diagnosticStatusField = NSTextField(labelWithString: "")
    private let recordButton = NSButton(title: "录制快捷键", target: nil, action: nil)
    private let refreshPermissionButton = NSButton(title: "重新检测", target: nil, action: nil)
    private let openPermissionButton = NSButton(title: "打开系统设置", target: nil, action: nil)
    private let resetPermissionButton = NSButton(title: "重置权限", target: nil, action: nil)
    private let openDiagnosticsButton = NSButton(title: "打开日志", target: nil, action: nil)
    private let closeButton = NSButton(title: "关闭", target: nil, action: nil)
    private let saveShortcutAction: @MainActor (KeyboardShortcut) -> Void
    private let autoSpeakChangeAction: @MainActor (Bool) -> Void
    private let onlineFallbackChangeAction: @MainActor (Bool) -> Void
    private let permissionStatusProvider: @MainActor () -> Bool
    private let shortcutStatusProvider: @MainActor () -> String
    private let diagnosticStatusProvider: @MainActor () -> String
    private let openAccessibilityAction: @MainActor () -> Void
    private let resetAccessibilityAction: @MainActor () -> Void
    private let openDiagnosticsAction: @MainActor () -> Void
    private var shortcut: KeyboardShortcut
    private var isAutoSpeakEnabled: Bool
    private var isOnlineFallbackEnabled: Bool
    private var keyMonitor: Any?

    init(
        shortcut: KeyboardShortcut,
        isAutoSpeakEnabled: Bool,
        isOnlineFallbackEnabled: Bool,
        saveShortcutAction: @escaping @MainActor (KeyboardShortcut) -> Void,
        autoSpeakChangeAction: @escaping @MainActor (Bool) -> Void,
        onlineFallbackChangeAction: @escaping @MainActor (Bool) -> Void,
        permissionStatusProvider: @escaping @MainActor () -> Bool,
        shortcutStatusProvider: @escaping @MainActor () -> String,
        diagnosticStatusProvider: @escaping @MainActor () -> String,
        openAccessibilityAction: @escaping @MainActor () -> Void,
        resetAccessibilityAction: @escaping @MainActor () -> Void,
        openDiagnosticsAction: @escaping @MainActor () -> Void
    ) {
        self.shortcut = shortcut
        self.isAutoSpeakEnabled = isAutoSpeakEnabled
        self.isOnlineFallbackEnabled = isOnlineFallbackEnabled
        self.saveShortcutAction = saveShortcutAction
        self.autoSpeakChangeAction = autoSpeakChangeAction
        self.onlineFallbackChangeAction = onlineFallbackChangeAction
        self.permissionStatusProvider = permissionStatusProvider
        self.shortcutStatusProvider = shortcutStatusProvider
        self.diagnosticStatusProvider = diagnosticStatusProvider
        self.openAccessibilityAction = openAccessibilityAction
        self.resetAccessibilityAction = resetAccessibilityAction
        self.openDiagnosticsAction = openDiagnosticsAction

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 600, height: 500),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.title = "词闪 - 设置"
        super.init(window: window)
        window.delegate = self
        buildInterface(in: window)
        renderShortcut()
        renderBehavior()
        renderPermissionStatus()
        renderDiagnostics()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        nil
    }

    func update(
        shortcut: KeyboardShortcut,
        isAutoSpeakEnabled: Bool,
        isOnlineFallbackEnabled: Bool
    ) {
        self.shortcut = shortcut
        self.isAutoSpeakEnabled = isAutoSpeakEnabled
        self.isOnlineFallbackEnabled = isOnlineFallbackEnabled
        renderShortcut()
        renderBehavior()
        renderPermissionStatus()
        renderDiagnostics()
    }

    func showSettings() {
        renderShortcut()
        renderBehavior()
        renderPermissionStatus()
        renderDiagnostics()
        guard let window else {
            return
        }

        window.center()
        showWindow(nil)
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) {
        stopRecording()
    }

    private func buildInterface(in window: NSWindow) {
        let rootView = NSView(frame: .zero)
        rootView.translatesAutoresizingMaskIntoConstraints = false
        window.contentView = rootView

        let titleField = makeSectionTitle("全局查词")

        shortcutField.font = .monospacedSystemFont(ofSize: 32, weight: .semibold)
        shortcutField.alignment = .center
        shortcutField.wantsLayer = true
        shortcutField.layer?.cornerRadius = 8
        shortcutField.layer?.backgroundColor = NSColor.controlBackgroundColor.cgColor

        statusField.font = .systemFont(ofSize: 13)
        statusField.textColor = .secondaryLabelColor
        statusField.lineBreakMode = .byWordWrapping
        statusField.maximumNumberOfLines = 2

        recordButton.target = self
        recordButton.action = #selector(startRecording)
        autoSpeakButton.target = self
        autoSpeakButton.action = #selector(toggleAutoSpeak)
        onlineFallbackButton.target = self
        onlineFallbackButton.action = #selector(toggleOnlineFallback)
        refreshPermissionButton.target = self
        refreshPermissionButton.action = #selector(refreshPermissionStatus)
        openPermissionButton.target = self
        openPermissionButton.action = #selector(openPermissionSettings)
        resetPermissionButton.target = self
        resetPermissionButton.action = #selector(resetPermissionSettings)
        openDiagnosticsButton.target = self
        openDiagnosticsButton.action = #selector(openDiagnosticsLog)
        closeButton.target = self
        closeButton.action = #selector(closeWindow)

        let shortcutButtonStack = NSStackView(views: [recordButton])
        shortcutButtonStack.orientation = .horizontal
        shortcutButtonStack.alignment = .centerY
        shortcutButtonStack.spacing = 8

        let behaviorTitleField = makeSectionTitle("行为")

        permissionStatusField.font = .systemFont(ofSize: 13)
        permissionStatusField.lineBreakMode = .byWordWrapping
        permissionStatusField.maximumNumberOfLines = 2

        let permissionTitleField = makeSectionTitle("权限")

        let permissionButtonStack = NSStackView(views: [
            refreshPermissionButton,
            openPermissionButton,
            resetPermissionButton
        ])
        permissionButtonStack.orientation = .horizontal
        permissionButtonStack.alignment = .centerY
        permissionButtonStack.spacing = 8

        diagnosticStatusField.font = .systemFont(ofSize: 13)
        diagnosticStatusField.textColor = .secondaryLabelColor
        diagnosticStatusField.lineBreakMode = .byWordWrapping
        diagnosticStatusField.maximumNumberOfLines = 2

        let diagnosticsTitleField = makeSectionTitle("诊断")
        let diagnosticsButtonStack = NSStackView(views: [openDiagnosticsButton])
        diagnosticsButtonStack.orientation = .horizontal
        diagnosticsButtonStack.alignment = .centerY
        diagnosticsButtonStack.spacing = 8

        let buttonStack = NSStackView(views: [closeButton])
        buttonStack.orientation = .horizontal
        buttonStack.alignment = .centerY
        buttonStack.spacing = 8

        let rootStack = NSStackView(views: [
            titleField,
            shortcutField,
            statusField,
            shortcutButtonStack,
            behaviorTitleField,
            autoSpeakButton,
            onlineFallbackButton,
            permissionTitleField,
            permissionStatusField,
            permissionButtonStack,
            diagnosticsTitleField,
            diagnosticStatusField,
            diagnosticsButtonStack,
            buttonStack
        ])
        rootStack.translatesAutoresizingMaskIntoConstraints = false
        rootStack.orientation = .vertical
        rootStack.alignment = .leading
        rootStack.distribution = .fill
        rootStack.spacing = 12

        rootView.addSubview(rootStack)

        NSLayoutConstraint.activate([
            rootStack.leadingAnchor.constraint(equalTo: rootView.leadingAnchor, constant: 20),
            rootStack.trailingAnchor.constraint(equalTo: rootView.trailingAnchor, constant: -20),
            rootStack.topAnchor.constraint(equalTo: rootView.topAnchor, constant: 18),
            rootStack.bottomAnchor.constraint(equalTo: rootView.bottomAnchor, constant: -16),

            shortcutField.widthAnchor.constraint(equalTo: rootStack.widthAnchor),
            shortcutField.heightAnchor.constraint(equalToConstant: 58),
            statusField.widthAnchor.constraint(equalTo: rootStack.widthAnchor),
            permissionStatusField.widthAnchor.constraint(equalTo: rootStack.widthAnchor),
            diagnosticStatusField.widthAnchor.constraint(equalTo: rootStack.widthAnchor),
            shortcutButtonStack.trailingAnchor.constraint(equalTo: rootStack.trailingAnchor),
            permissionButtonStack.trailingAnchor.constraint(equalTo: rootStack.trailingAnchor),
            diagnosticsButtonStack.trailingAnchor.constraint(equalTo: rootStack.trailingAnchor),
            buttonStack.trailingAnchor.constraint(equalTo: rootStack.trailingAnchor)
        ])
    }

    private func makeSectionTitle(_ title: String) -> NSTextField {
        let field = NSTextField(labelWithString: title)
        field.font = .systemFont(ofSize: 15, weight: .semibold)
        field.textColor = .labelColor
        return field
    }

    private func renderShortcut() {
        shortcutField.stringValue = shortcut.displayText
        let status = shortcutStatusProvider()
        if status.isEmpty {
            statusField.stringValue = "点击“录制快捷键”，然后按一个组合键，例如 ⌥L 或 ⌘⇧L。"
        } else {
            statusField.stringValue = status
        }
    }

    private func renderBehavior() {
        autoSpeakButton.state = isAutoSpeakEnabled ? .on : .off
        onlineFallbackButton.state = isOnlineFallbackEnabled ? .on : .off
    }

    private func renderPermissionStatus() {
        if permissionStatusProvider() {
            permissionStatusField.stringValue = "辅助功能权限：已允许。全局快捷键可以读取当前选中文本。"
            permissionStatusField.textColor = .systemGreen
        } else {
            permissionStatusField.stringValue = "辅助功能权限：未检测到。如果已经授权仍无效，请点“重置权限”，再重新允许词闪。"
            permissionStatusField.textColor = .systemOrange
        }
    }

    private func renderDiagnostics() {
        diagnosticStatusField.stringValue = "最近状态：\(diagnosticStatusProvider())"
    }

    @objc private func startRecording() {
        stopRecording()
        shortcutField.stringValue = "按下快捷键"
        statusField.stringValue = "请按至少一个修饰键加一个按键。"
        recordButton.isEnabled = false

        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else {
                return event
            }

            self.captureShortcut(from: event)
            return nil
        }
    }

    private func captureShortcut(from event: NSEvent) {
        guard let shortcut = KeyboardShortcut(event: event) else {
            shortcutField.stringValue = self.shortcut.displayText
            statusField.stringValue = "这个组合不适合作为全局快捷键，请按类似 ⌥L 或 ⌘⇧L 的组合。"
            stopRecording()
            return
        }

        self.shortcut = shortcut
        saveShortcutAction(shortcut)
        stopRecording()
        shortcutField.stringValue = shortcut.displayText
        let status = shortcutStatusProvider()
        statusField.stringValue = status.isEmpty ? "已保存，新的快捷键会立刻生效。" : status
    }

    private func stopRecording() {
        if let keyMonitor {
            NSEvent.removeMonitor(keyMonitor)
            self.keyMonitor = nil
        }
        recordButton.isEnabled = true
    }

    @objc private func toggleAutoSpeak() {
        isAutoSpeakEnabled = autoSpeakButton.state == .on
        autoSpeakChangeAction(isAutoSpeakEnabled)
    }

    @objc private func toggleOnlineFallback() {
        isOnlineFallbackEnabled = onlineFallbackButton.state == .on
        onlineFallbackChangeAction(isOnlineFallbackEnabled)
    }

    @objc private func refreshPermissionStatus() {
        renderPermissionStatus()
    }

    @objc private func openPermissionSettings() {
        openAccessibilityAction()
        renderPermissionStatus()
    }

    @objc private func resetPermissionSettings() {
        resetAccessibilityAction()
        renderPermissionStatus()
        renderDiagnostics()
    }

    @objc private func openDiagnosticsLog() {
        openDiagnosticsAction()
    }

    @objc private func closeWindow() {
        close()
    }
}

private enum SelectedTextResult {
    case success(String)
    case empty
    case permissionRequired
}

private struct PasteboardSnapshot {
    private let items: [NSPasteboardItem]

    static func capture(from pasteboard: NSPasteboard) -> PasteboardSnapshot {
        let copiedItems: [NSPasteboardItem] = pasteboard.pasteboardItems?.map { originalItem in
            let copiedItem = NSPasteboardItem()
            for type in originalItem.types {
                if let data = originalItem.data(forType: type) {
                    copiedItem.setData(data, forType: type)
                } else if let string = originalItem.string(forType: type) {
                    copiedItem.setString(string, forType: type)
                }
            }
            return copiedItem
        } ?? []

        return PasteboardSnapshot(items: copiedItems)
    }

    func restore(to pasteboard: NSPasteboard) {
        pasteboard.clearContents()
        if !items.isEmpty {
            pasteboard.writeObjects(items)
        }
    }
}
