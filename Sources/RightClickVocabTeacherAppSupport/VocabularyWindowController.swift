import AppKit
import Foundation
import RightClickVocabTeacherCore

@MainActor public final class VocabularyWindowController: NSWindowController {
    private let store: any VocabularyStoring
    private let queryField = NSSearchField(frame: .zero)
    private let suggestionsContainer = NSStackView(frame: .zero)
    private let suggestionsStack = NSStackView(frame: .zero)
    private let summaryField = NSTextField(labelWithString: "")
    private let emptyStateField = NSTextField(labelWithString: "")
    private let tableView = NSTableView(frame: .zero)
    private let scrollView = NSScrollView(frame: .zero)
    private let lookupButton = NSButton(title: "查词", target: nil, action: nil)
    private let settingsButton = NSButton(title: "设置", target: nil, action: nil)
    private let refreshButton = NSButton(title: "刷新", target: nil, action: nil)
    private let reviewButton = NSButton(title: "开始考核", target: nil, action: nil)
    private let closeButton = NSButton(title: "关闭", target: nil, action: nil)
    private let lookupAction: @MainActor (String) -> Void
    private let suggestionsProvider: @MainActor (String) -> [LookupSuggestion]
    private let startReviewAction: @MainActor () -> Void
    private let openSettingsAction: @MainActor () -> Void
    private let dateFormatter: DateFormatter
    private var entries: [VocabularyEntry] = []
    private var suggestionTerms: [String] = []

    public init(
        store: any VocabularyStoring,
        lookupAction: @escaping @MainActor (String) -> Void,
        suggestionsProvider: @escaping @MainActor (String) -> [LookupSuggestion] = { _ in [] },
        startReviewAction: @escaping @MainActor () -> Void,
        openSettingsAction: @escaping @MainActor () -> Void
    ) {
        self.store = store
        self.lookupAction = lookupAction
        self.suggestionsProvider = suggestionsProvider
        self.startReviewAction = startReviewAction
        self.openSettingsAction = openSettingsAction
        self.dateFormatter = DateFormatter()
        dateFormatter.locale = Locale(identifier: "zh_Hans")
        dateFormatter.dateStyle = .short
        dateFormatter.timeStyle = .short

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 760, height: 540),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "词闪"
        window.minSize = NSSize(width: 620, height: 420)
        super.init(window: window)
        buildInterface(in: window)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        nil
    }

    public func showVocabulary() {
        reloadContent()
        renderAutocompleteSuggestions(for: queryField.stringValue)
        presentWindow()
    }

    private func buildInterface(in window: NSWindow) {
        let rootView = NSView(frame: .zero)
        rootView.translatesAutoresizingMaskIntoConstraints = false
        window.contentView = rootView

        queryField.placeholderString = "输入英文单词或短语"
        queryField.font = .systemFont(ofSize: 16)
        queryField.target = self
        queryField.action = #selector(lookupTypedQuery)
        queryField.delegate = self

        suggestionsStack.orientation = .horizontal
        suggestionsStack.alignment = .centerY
        suggestionsStack.spacing = 8

        suggestionsContainer.orientation = .horizontal
        suggestionsContainer.alignment = .centerY
        suggestionsContainer.spacing = 8
        suggestionsContainer.isHidden = true
        suggestionsContainer.addArrangedSubview(suggestionsStack)

        summaryField.font = .systemFont(ofSize: 14, weight: .medium)
        summaryField.textColor = .secondaryLabelColor

        emptyStateField.font = .systemFont(ofSize: 15)
        emptyStateField.textColor = .secondaryLabelColor
        emptyStateField.alignment = .center
        emptyStateField.maximumNumberOfLines = 2

        configureTable()

        scrollView.documentView = tableView
        scrollView.hasVerticalScroller = true
        scrollView.drawsBackground = true
        scrollView.borderType = .bezelBorder

        lookupButton.bezelStyle = .rounded
        lookupButton.target = self
        lookupButton.action = #selector(lookupTypedQuery)
        settingsButton.target = self
        settingsButton.action = #selector(openSettings)
        refreshButton.target = self
        refreshButton.action = #selector(refreshVocabulary)
        reviewButton.target = self
        reviewButton.action = #selector(startReview)
        closeButton.target = self
        closeButton.action = #selector(closeWindow)

        let lookupStack = NSStackView(views: [queryField, lookupButton])
        lookupStack.orientation = .horizontal
        lookupStack.alignment = .centerY
        lookupStack.distribution = .fill
        lookupStack.spacing = 10

        let buttonStack = NSStackView(views: [settingsButton, refreshButton, reviewButton, closeButton])
        buttonStack.orientation = .horizontal
        buttonStack.alignment = .centerY
        buttonStack.spacing = 8

        let rootStack = NSStackView(views: [
            lookupStack,
            suggestionsContainer,
            summaryField,
            emptyStateField,
            scrollView,
            buttonStack
        ])
        rootStack.translatesAutoresizingMaskIntoConstraints = false
        rootStack.orientation = .vertical
        rootStack.alignment = .leading
        rootStack.distribution = .fill
        rootStack.spacing = 12

        rootView.addSubview(rootStack)

        NSLayoutConstraint.activate([
            rootStack.leadingAnchor.constraint(equalTo: rootView.leadingAnchor, constant: 24),
            rootStack.trailingAnchor.constraint(equalTo: rootView.trailingAnchor, constant: -24),
            rootStack.topAnchor.constraint(equalTo: rootView.topAnchor, constant: 24),
            rootStack.bottomAnchor.constraint(equalTo: rootView.bottomAnchor, constant: -18),

            lookupStack.widthAnchor.constraint(equalTo: rootStack.widthAnchor),
            suggestionsContainer.widthAnchor.constraint(equalTo: rootStack.widthAnchor),
            queryField.heightAnchor.constraint(equalToConstant: 32),
            lookupButton.widthAnchor.constraint(equalToConstant: 80),
            summaryField.widthAnchor.constraint(equalTo: rootStack.widthAnchor),
            emptyStateField.widthAnchor.constraint(equalTo: rootStack.widthAnchor),
            emptyStateField.heightAnchor.constraint(equalToConstant: 64),
            scrollView.widthAnchor.constraint(equalTo: rootStack.widthAnchor),
            scrollView.heightAnchor.constraint(greaterThanOrEqualToConstant: 280),
            buttonStack.trailingAnchor.constraint(equalTo: rootStack.trailingAnchor)
        ])
    }

    private func configureTable() {
        tableView.delegate = self
        tableView.dataSource = self
        tableView.headerView = NSTableHeaderView()
        tableView.rowHeight = 58
        tableView.usesAlternatingRowBackgroundColors = true
        tableView.allowsColumnResizing = true
        tableView.allowsEmptySelection = true
        tableView.columnAutoresizingStyle = .uniformColumnAutoresizingStyle

        addColumn(identifier: "word", title: "单词", width: 140)
        addColumn(identifier: "state", title: "状态", width: 74)
        addColumn(identifier: "count", title: "次数", width: 64)
        addColumn(identifier: "lastLookup", title: "最近查询", width: 150)
        addColumn(identifier: "definition", title: "释义摘要", width: 320)
    }

    private func addColumn(identifier: String, title: String, width: CGFloat) {
        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier(identifier))
        column.title = title
        column.width = width
        column.minWidth = min(width, 70)
        tableView.addTableColumn(column)
    }

    private func reloadContent() {
        entries = store.allEntries()
        let learningCount = entries.filter(\.isLearning).count
        let dueCount = store.dueLearningEntries(now: nil).count
        summaryField.stringValue = "共 \(entries.count) 个历史单词，\(learningCount) 个不会单词，\(dueCount) 个待考核"
        reviewButton.isEnabled = learningCount > 0

        let isEmpty = entries.isEmpty
        emptyStateField.isHidden = !isEmpty
        scrollView.isHidden = isEmpty
        if isEmpty {
            emptyStateField.stringValue = "还没有查词历史。直接在上方输入英文单词或短语，然后点“查词”。"
        }

        tableView.reloadData()
    }

    private func stateText(for entry: VocabularyEntry) -> String {
        if entry.isLearning {
            return "不会"
        }
        if entry.correctStreak >= 3 {
            return "已掌握"
        }
        return "历史"
    }

    private func definitionPreview(for entry: VocabularyEntry) -> String {
        let normalized = entry.definition
            .replacingOccurrences(of: "\n", with: " ")
            .split(separator: " ")
            .joined(separator: " ")

        guard normalized.count > 150 else {
            return normalized
        }

        return String(normalized.prefix(150)) + "..."
    }

    private func presentWindow() {
        guard let window else {
            return
        }

        window.center()
        showWindow(nil)
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(queryField)
    }

    @objc private func lookupTypedQuery() {
        let query = queryField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else {
            NSSound.beep()
            return
        }

        lookupAction(query)
        reloadContent()
        renderAutocompleteSuggestions(for: queryField.stringValue)
    }

    private func renderAutocompleteSuggestions(for rawQuery: String) {
        let query = rawQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        let suggestions = query.isEmpty ? [] : suggestionsProvider(query)
        suggestionTerms = suggestions.map(\.term)

        clearArrangedSubviews(from: suggestionsStack)
        suggestionsContainer.isHidden = suggestions.isEmpty

        guard !suggestions.isEmpty else {
            return
        }

        let label = NSTextField(labelWithString: "联想")
        label.font = .systemFont(ofSize: 13, weight: .medium)
        label.textColor = .secondaryLabelColor
        suggestionsStack.addArrangedSubview(label)

        for (index, suggestion) in suggestions.prefix(8).enumerated() {
            let button = NSButton(title: suggestion.term, target: self, action: #selector(chooseSuggestion(_:)))
            button.bezelStyle = .rounded
            button.tag = index
            button.toolTip = tooltip(for: suggestion.reason)
            suggestionsStack.addArrangedSubview(button)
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

    @objc private func chooseSuggestion(_ sender: NSButton) {
        guard sender.tag >= 0,
              sender.tag < suggestionTerms.count else {
            return
        }

        queryField.stringValue = suggestionTerms[sender.tag]
        lookupTypedQuery()
    }

    @objc private func openSettings() {
        openSettingsAction()
    }

    @objc private func refreshVocabulary() {
        reloadContent()
    }

    @objc private func startReview() {
        startReviewAction()
    }

    @objc private func closeWindow() {
        close()
    }
}

extension VocabularyWindowController: NSSearchFieldDelegate {
    public nonisolated func controlTextDidChange(_ obj: Notification) {
        MainActor.assumeIsolated {
            renderAutocompleteSuggestions(for: queryField.stringValue)
        }
    }
}

extension VocabularyWindowController: NSTableViewDataSource, NSTableViewDelegate {
    public nonisolated func numberOfRows(in tableView: NSTableView) -> Int {
        MainActor.assumeIsolated {
            entries.count
        }
    }

    public nonisolated func tableView(
        _ tableView: NSTableView,
        viewFor tableColumn: NSTableColumn?,
        row: Int
    ) -> NSView? {
        MainActor.assumeIsolated {
            guard row < entries.count else {
                return nil
            }

            let entry = entries[row]
            let identifier = tableColumn?.identifier.rawValue ?? ""
            let text: String
            switch identifier {
            case "word":
                text = entry.query
            case "state":
                text = stateText(for: entry)
            case "count":
                text = "\(entry.lookupCount)"
            case "lastLookup":
                text = dateFormatter.string(from: entry.lastLookupAt)
            case "definition":
                text = definitionPreview(for: entry)
            default:
                text = ""
            }

            return makeCell(identifier: identifier, text: text, isDefinition: identifier == "definition")
        }
    }

    private func makeCell(identifier: String, text: String, isDefinition: Bool) -> NSTableCellView {
        let cellIdentifier = NSUserInterfaceItemIdentifier("cell-\(identifier)")
        let cell = NSTableCellView(frame: .zero)
        cell.identifier = cellIdentifier

        let field = NSTextField(labelWithString: text)
        field.translatesAutoresizingMaskIntoConstraints = false
        field.font = isDefinition ? .systemFont(ofSize: 13) : .systemFont(ofSize: 14, weight: identifier == "word" ? .semibold : .regular)
        field.textColor = isDefinition ? .secondaryLabelColor : .labelColor
        field.lineBreakMode = .byTruncatingTail
        field.maximumNumberOfLines = isDefinition ? 2 : 1

        cell.addSubview(field)
        cell.textField = field

        NSLayoutConstraint.activate([
            field.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 8),
            field.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -8),
            field.centerYAnchor.constraint(equalTo: cell.centerYAnchor)
        ])

        return cell
    }
}
