import AppKit
import Foundation

@MainActor public final class ResultWindowController: NSWindowController {
    private let titleField = NSTextField(labelWithString: "")
    private let statusField = NSTextField(labelWithString: "")
    private let textView = NSTextView(frame: .zero)
    private let scrollView = NSScrollView(frame: .zero)
    private let speakButton = NSButton(title: "重新朗读", target: nil, action: nil)
    private let copyButton = NSButton(title: "复制释义", target: nil, action: nil)
    private let closeButton = NSButton(title: "关闭", target: nil, action: nil)

    private var currentQuery = ""
    private var currentDefinition = ""
    private var speakAction: (@MainActor (String) -> Void)?

    public init() {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 560, height: 380),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "右键英语词汇老师"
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
        speakAction: @escaping @MainActor (String) -> Void
    ) {
        currentQuery = query
        currentDefinition = definition
        self.speakAction = speakAction

        titleField.stringValue = query
        statusField.stringValue = "系统词典释义"
        textView.string = definition
        speakButton.isEnabled = true
        copyButton.isEnabled = true
        presentWindow()
    }

    public func showFailure(title: String, message: String) {
        currentQuery = ""
        currentDefinition = message
        speakAction = nil

        titleField.stringValue = title
        statusField.stringValue = "未完成查询"
        textView.string = message
        speakButton.isEnabled = false
        copyButton.isEnabled = true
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

        speakButton.target = self
        speakButton.action = #selector(speakAgain)
        copyButton.target = self
        copyButton.action = #selector(copyDefinition)
        closeButton.target = self
        closeButton.action = #selector(closeWindow)

        let buttonStack = NSStackView(views: [speakButton, copyButton, closeButton])
        buttonStack.orientation = .horizontal
        buttonStack.alignment = .centerY
        buttonStack.distribution = .fill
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
            scrollView.heightAnchor.constraint(greaterThanOrEqualToConstant: 190),

            buttonStack.trailingAnchor.constraint(equalTo: rootStack.trailingAnchor)
        ])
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
