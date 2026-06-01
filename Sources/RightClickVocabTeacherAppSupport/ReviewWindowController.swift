import AppKit
import Foundation
import RightClickVocabTeacherCore

@MainActor public final class ReviewWindowController: NSWindowController {
    private let store: any VocabularyStoring
    private let speechService: SpeechServicing
    private let titleField = NSTextField(labelWithString: "")
    private let statusField = NSTextField(labelWithString: "")
    private let textView = NSTextView(frame: .zero)
    private let scrollView = NSScrollView(frame: .zero)
    private let revealButton = NSButton(title: "显示释义", target: nil, action: nil)
    private let knownButton = NSButton(title: "认识了", target: nil, action: nil)
    private let unknownButton = NSButton(title: "还不会", target: nil, action: nil)
    private let closeButton = NSButton(title: "关闭", target: nil, action: nil)
    private var reviewEntries: [VocabularyEntry] = []
    private var currentIndex = 0
    private var isDefinitionRevealed = false

    public init(
        store: any VocabularyStoring,
        speechService: SpeechServicing
    ) {
        self.store = store
        self.speechService = speechService

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 560, height: 360),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "词闪 - 考核"
        window.minSize = NSSize(width: 440, height: 300)
        super.init(window: window)
        buildInterface(in: window)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        nil
    }

    public func startReview() {
        let dueEntries = store.dueLearningEntries(now: nil)
        reviewEntries = dueEntries.isEmpty ? store.learningEntries() : dueEntries
        currentIndex = 0
        isDefinitionRevealed = false
        renderCurrentEntry()
        presentWindow()
    }

    private func buildInterface(in window: NSWindow) {
        let rootView = NSView(frame: .zero)
        rootView.translatesAutoresizingMaskIntoConstraints = false
        window.contentView = rootView

        titleField.font = .systemFont(ofSize: 28, weight: .semibold)
        titleField.lineBreakMode = .byTruncatingTail
        titleField.maximumNumberOfLines = 1

        statusField.font = .systemFont(ofSize: 13)
        statusField.textColor = .secondaryLabelColor

        textView.isEditable = false
        textView.isSelectable = true
        textView.font = .systemFont(ofSize: 15)
        textView.textColor = .labelColor
        textView.backgroundColor = .textBackgroundColor
        textView.textContainerInset = NSSize(width: 10, height: 10)
        textView.isHorizontallyResizable = false
        textView.isVerticallyResizable = true
        textView.textContainer?.widthTracksTextView = true

        scrollView.documentView = textView
        scrollView.hasVerticalScroller = true
        scrollView.drawsBackground = true
        scrollView.borderType = .bezelBorder

        revealButton.target = self
        revealButton.action = #selector(revealDefinition)
        knownButton.target = self
        knownButton.action = #selector(markKnown)
        unknownButton.target = self
        unknownButton.action = #selector(markUnknown)
        closeButton.target = self
        closeButton.action = #selector(closeWindow)

        let buttonStack = NSStackView(views: [revealButton, knownButton, unknownButton, closeButton])
        buttonStack.orientation = .horizontal
        buttonStack.alignment = .centerY
        buttonStack.spacing = 8

        let rootStack = NSStackView(views: [titleField, statusField, scrollView, buttonStack])
        rootStack.translatesAutoresizingMaskIntoConstraints = false
        rootStack.orientation = .vertical
        rootStack.alignment = .leading
        rootStack.distribution = .fill
        rootStack.spacing = 10

        rootView.addSubview(rootStack)

        NSLayoutConstraint.activate([
            rootStack.leadingAnchor.constraint(equalTo: rootView.leadingAnchor, constant: 20),
            rootStack.trailingAnchor.constraint(equalTo: rootView.trailingAnchor, constant: -20),
            rootStack.topAnchor.constraint(equalTo: rootView.topAnchor, constant: 20),
            rootStack.bottomAnchor.constraint(equalTo: rootView.bottomAnchor, constant: -16),

            titleField.widthAnchor.constraint(equalTo: rootStack.widthAnchor),
            statusField.widthAnchor.constraint(equalTo: rootStack.widthAnchor),
            scrollView.widthAnchor.constraint(equalTo: rootStack.widthAnchor),
            scrollView.heightAnchor.constraint(greaterThanOrEqualToConstant: 150),
            buttonStack.trailingAnchor.constraint(equalTo: rootStack.trailingAnchor)
        ])
    }

    private func renderCurrentEntry() {
        guard currentIndex < reviewEntries.count else {
            titleField.stringValue = "本轮完成"
            statusField.stringValue = "不会单词会按记忆情况安排下一次考核"
            textView.string = "做得不错。本轮考核已经结束，可以关闭窗口或稍后再从菜单栏开始。"
            setReviewButtonsEnabled(false)
            return
        }

        let entry = reviewEntries[currentIndex]
        titleField.stringValue = entry.query
        statusField.stringValue = "第 \(currentIndex + 1) / \(reviewEntries.count) 个 · 先回想释义，再显示答案"
        textView.string = isDefinitionRevealed ? entry.definition : "先在心里说出释义，再点击“显示释义”。"
        setReviewButtonsEnabled(true)
        revealButton.isEnabled = !isDefinitionRevealed
        speechService.speak(entry.query)
    }

    private func setReviewButtonsEnabled(_ enabled: Bool) {
        revealButton.isEnabled = enabled
        knownButton.isEnabled = enabled
        unknownButton.isEnabled = enabled
    }

    private func finishCurrentEntry(remembered: Bool) {
        guard currentIndex < reviewEntries.count else {
            return
        }

        let entry = reviewEntries[currentIndex]
        do {
            _ = try store.recordReview(query: entry.query, remembered: remembered)
        } catch {
            NSSound.beep()
        }

        currentIndex += 1
        isDefinitionRevealed = false
        renderCurrentEntry()
    }

    private func presentWindow() {
        guard let window else {
            return
        }

        window.center()
        showWindow(nil)
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    @objc private func revealDefinition() {
        isDefinitionRevealed = true
        renderCurrentEntry()
    }

    @objc private func markKnown() {
        finishCurrentEntry(remembered: true)
    }

    @objc private func markUnknown() {
        finishCurrentEntry(remembered: false)
    }

    @objc private func closeWindow() {
        close()
    }
}
