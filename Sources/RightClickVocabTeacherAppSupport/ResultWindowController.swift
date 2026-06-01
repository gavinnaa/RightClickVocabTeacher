import AppKit
import Foundation
import RightClickVocabTeacherCore

@MainActor public final class ResultWindowController: NSWindowController {
    private let titleField = NSTextField(labelWithString: "")
    private let statusField = NSTextField(labelWithString: "")
    private let textView = NSTextView(frame: .zero)
    private let scrollView = NSScrollView(frame: .zero)
    private let suggestionsContainer = NSStackView(frame: .zero)
    private let suggestionsTitleField = NSTextField(labelWithString: "可能想查")
    private let suggestionsStack = NSStackView(frame: .zero)
    private let speakButton = NSButton(title: "重新朗读", target: nil, action: nil)
    private let learningButton = NSButton(title: "加入不会", target: nil, action: nil)
    private let vocabularyButton = NSButton(title: "生词本", target: nil, action: nil)
    private let reviewButton = NSButton(title: "考核", target: nil, action: nil)
    private let onlineFallbackButton = NSButton(title: "在线补查", target: nil, action: nil)
    private let copyButton = NSButton(title: "复制释义", target: nil, action: nil)
    private let closeButton = NSButton(title: "关闭", target: nil, action: nil)

    private var currentQuery = ""
    private var currentDefinition = ""
    private var suggestionTerms: [String] = []
    private var speakAction: (@MainActor (String) -> Void)?
    private var learningAction: (@MainActor (String) -> String)?
    private var vocabularyAction: (@MainActor () -> Void)?
    private var reviewAction: (@MainActor () -> Void)?
    private var suggestionAction: (@MainActor (String) -> Void)?
    private var onlineFallbackAction: (@MainActor (String) -> Void)?

    public init() {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 560, height: 380),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "词闪"
        window.minSize = NSSize(width: 420, height: 300)
        super.init(window: window)
        buildInterface(in: window)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        nil
    }

    public func showSuccess(
        query: String,
        definition: String,
        status: String,
        speakAction: @escaping @MainActor (String) -> Void,
        learningAction: @escaping @MainActor (String) -> String,
        vocabularyAction: @escaping @MainActor () -> Void,
        reviewAction: @escaping @MainActor () -> Void
    ) {
        currentQuery = query
        currentDefinition = definition
        self.speakAction = speakAction
        self.learningAction = learningAction
        self.vocabularyAction = vocabularyAction
        self.reviewAction = reviewAction
        suggestionAction = nil
        onlineFallbackAction = nil

        titleField.stringValue = query
        statusField.stringValue = status
        textView.string = definition
        renderSuggestions([])
        speakButton.isEnabled = true
        learningButton.isEnabled = true
        vocabularyButton.isEnabled = true
        reviewButton.isEnabled = true
        onlineFallbackButton.isHidden = true
        copyButton.isEnabled = true
        presentWindow()
    }

    public func showFailure(
        title: String,
        message: String,
        query: String? = nil,
        suggestions: [LookupSuggestion] = [],
        suggestionAction: (@MainActor (String) -> Void)? = nil,
        onlineFallbackAction: (@MainActor (String) -> Void)? = nil
    ) {
        currentQuery = query ?? ""
        currentDefinition = message
        speakAction = nil
        learningAction = nil
        self.suggestionAction = suggestionAction
        self.onlineFallbackAction = onlineFallbackAction

        titleField.stringValue = title
        statusField.stringValue = "未完成查询"
        textView.string = message
        renderSuggestions(suggestions)
        speakButton.isEnabled = false
        learningButton.isEnabled = false
        vocabularyButton.isEnabled = true
        reviewButton.isEnabled = true
        onlineFallbackButton.isHidden = onlineFallbackAction == nil || currentQuery.isEmpty
        copyButton.isEnabled = true
        presentWindow()
    }

    public func showLoading(title: String, message: String) {
        currentDefinition = message
        speakAction = nil
        learningAction = nil
        suggestionAction = nil

        titleField.stringValue = title
        statusField.stringValue = "正在查询"
        textView.string = message
        renderSuggestions([])
        speakButton.isEnabled = false
        learningButton.isEnabled = false
        onlineFallbackButton.isHidden = true
        copyButton.isEnabled = false
        presentWindow()
    }

    private func buildInterface(in window: NSWindow) {
        let rootView = NSView(frame: .zero)
        rootView.translatesAutoresizingMaskIntoConstraints = false
        window.contentView = rootView

        titleField.font = .systemFont(ofSize: 24, weight: .semibold)
        titleField.lineBreakMode = .byTruncatingTail
        titleField.maximumNumberOfLines = 1

        statusField.font = .systemFont(ofSize: 13, weight: .regular)
        statusField.textColor = .secondaryLabelColor

        textView.isEditable = false
        textView.isSelectable = true
        textView.font = .systemFont(ofSize: 15)
        textView.textColor = .labelColor
        textView.backgroundColor = .textBackgroundColor
        textView.textContainerInset = NSSize(width: 10, height: 10)
        textView.isHorizontallyResizable = false
        textView.isVerticallyResizable = true
        textView.autoresizingMask = [.width]
        textView.textContainer?.widthTracksTextView = true

        scrollView.documentView = textView
        scrollView.hasVerticalScroller = true
        scrollView.drawsBackground = true
        scrollView.borderType = .bezelBorder

        suggestionsTitleField.font = .systemFont(ofSize: 13, weight: .medium)
        suggestionsTitleField.textColor = .secondaryLabelColor

        suggestionsStack.orientation = .vertical
        suggestionsStack.alignment = .leading
        suggestionsStack.spacing = 6

        suggestionsContainer.orientation = .vertical
        suggestionsContainer.alignment = .leading
        suggestionsContainer.spacing = 6
        suggestionsContainer.addArrangedSubview(suggestionsTitleField)
        suggestionsContainer.addArrangedSubview(suggestionsStack)
        suggestionsContainer.isHidden = true

        speakButton.target = self
        speakButton.action = #selector(speakAgain)
        learningButton.target = self
        learningButton.action = #selector(markAsLearning)
        vocabularyButton.target = self
        vocabularyButton.action = #selector(openVocabulary)
        reviewButton.target = self
        reviewButton.action = #selector(startReview)
        onlineFallbackButton.target = self
        onlineFallbackButton.action = #selector(lookupOnline)
        onlineFallbackButton.isHidden = true
        copyButton.target = self
        copyButton.action = #selector(copyDefinition)
        closeButton.target = self
        closeButton.action = #selector(closeWindow)

        let buttonStack = NSStackView(views: [
            speakButton,
            learningButton,
            vocabularyButton,
            reviewButton,
            onlineFallbackButton,
            copyButton,
            closeButton
        ])
        buttonStack.orientation = .horizontal
        buttonStack.alignment = .centerY
        buttonStack.distribution = .fill
        buttonStack.spacing = 8

        let rootStack = NSStackView(views: [titleField, statusField, scrollView, suggestionsContainer, buttonStack])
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
            scrollView.heightAnchor.constraint(greaterThanOrEqualToConstant: 190),
            suggestionsContainer.widthAnchor.constraint(equalTo: rootStack.widthAnchor),

            buttonStack.trailingAnchor.constraint(equalTo: rootStack.trailingAnchor)
        ])
    }

    private func renderSuggestions(_ suggestions: [LookupSuggestion]) {
        suggestionTerms = suggestions.map(\.term)
        clearArrangedSubviews(from: suggestionsStack)
        suggestionsContainer.isHidden = suggestions.isEmpty

        guard !suggestions.isEmpty else {
            return
        }

        for rowStart in stride(from: 0, to: suggestions.count, by: 4) {
            let row = NSStackView(frame: .zero)
            row.orientation = .horizontal
            row.alignment = .centerY
            row.spacing = 8

            for index in rowStart..<min(rowStart + 4, suggestions.count) {
                let suggestion = suggestions[index]
                let button = NSButton(title: suggestion.term, target: self, action: #selector(chooseSuggestion(_:)))
                button.bezelStyle = .rounded
                button.tag = index
                button.toolTip = tooltip(for: suggestion.reason)
                row.addArrangedSubview(button)
            }

            suggestionsStack.addArrangedSubview(row)
        }
    }

    private func clearArrangedSubviews(from stackView: NSStackView) {
        for view in stackView.arrangedSubviews {
            stackView.removeArrangedSubview(view)
            view.removeFromSuperview()
        }
    }

    private func tooltip(for reason: LookupSuggestionReason) -> String {
        switch reason {
        case .wordForm:
            "词形还原候选"
        case .history:
            "来自查词历史"
        case .prefix:
            "本地词库前缀联想"
        case .spelling:
            "本地词库相似拼写"
        }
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

    @objc private func speakAgain() {
        guard !currentQuery.isEmpty else {
            return
        }

        speakAction?(currentQuery)
    }

    @objc private func markAsLearning() {
        guard !currentQuery.isEmpty else {
            return
        }

        statusField.stringValue = learningAction?(currentQuery) ?? "无法加入不会单词。"
    }

    @objc private func openVocabulary() {
        vocabularyAction?()
    }

    @objc private func startReview() {
        reviewAction?()
    }

    @objc private func chooseSuggestion(_ sender: NSButton) {
        guard sender.tag >= 0,
              sender.tag < suggestionTerms.count else {
            return
        }

        suggestionAction?(suggestionTerms[sender.tag])
    }

    @objc private func lookupOnline() {
        guard !currentQuery.isEmpty else {
            return
        }

        onlineFallbackAction?(currentQuery)
    }

    @objc private func copyDefinition() {
        guard !currentDefinition.isEmpty else {
            return
        }

        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(currentDefinition, forType: .string)
    }

    @objc private func closeWindow() {
        close()
    }
}
