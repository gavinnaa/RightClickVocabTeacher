import AppKit
import Foundation
import RightClickVocabTeacherCore

@MainActor public final class LookupCoordinator: SelectionLookupHandling {
    private let lookupEngine: any LookupEngining
    private let onlineLookup: (any OnlineLookupProviding)?
    private let speechService: SpeechServicing
    private let resultWindowController: ResultWindowController
    private let vocabularyStore: any VocabularyStoring
    private let openVocabularyAction: @MainActor () -> Void
    private let startReviewAction: @MainActor () -> Void
    private let shouldAutoSpeak: @MainActor () -> Bool
    private let shouldAllowOnlineLookup: @MainActor () -> Bool

    public init(
        lookupEngine: any LookupEngining,
        onlineLookup: (any OnlineLookupProviding)? = nil,
        speechService: SpeechServicing,
        resultWindowController: ResultWindowController,
        vocabularyStore: any VocabularyStoring,
        openVocabularyAction: @escaping @MainActor () -> Void,
        startReviewAction: @escaping @MainActor () -> Void,
        shouldAutoSpeak: @escaping @MainActor () -> Bool = { true },
        shouldAllowOnlineLookup: @escaping @MainActor () -> Bool = { true }
    ) {
        self.lookupEngine = lookupEngine
        self.onlineLookup = onlineLookup
        self.speechService = speechService
        self.resultWindowController = resultWindowController
        self.vocabularyStore = vocabularyStore
        self.openVocabularyAction = openVocabularyAction
        self.startReviewAction = startReviewAction
        self.shouldAutoSpeak = shouldAutoSpeak
        self.shouldAllowOnlineLookup = shouldAllowOnlineLookup
    }

    public func handleSelection(_ selectedText: String) {
        do {
            let input = try TextNormalizer.normalizeSelection(selectedText)
            let result = try lookupEngine.lookup(input, history: historyQueries())
            presentLookupResult(result)
            if shouldAutoSpeak() {
                speechService.speak(result.query)
            }
        } catch LookupError.noDefinitionWithSuggestions(let query, let suggestions) {
            presentLookupFailure(
                query: query,
                message: userFacingMessage(for: LookupError.noDefinitionWithSuggestions(query: query, suggestions: suggestions)),
                suggestions: suggestions
            )
            NSSound.beep()
        } catch {
            resultWindowController.showFailure(
                title: "无法查词",
                message: userFacingMessage(for: error),
                query: nil
            )
            NSSound.beep()
        }
    }

    public func suggestions(for query: String, limit: Int = 8) -> [LookupSuggestion] {
        lookupEngine.suggestions(
            for: query,
            history: historyQueries(),
            limit: limit
        )
    }

    private func userFacingMessage(for error: Error) -> String {
        if let localizedError = error as? LocalizedError,
           let description = localizedError.errorDescription {
            return description
        }

        return "处理选中文本时发生未知错误。"
    }

    private func presentLookupResult(_ result: LookupResult) {
        let status = recordLookupStatus(result: result)
        resultWindowController.showSuccess(
            query: result.query,
            definition: result.definition,
            status: status,
            speakAction: { [speechService] query in
                speechService.speak(query)
            },
            learningAction: { [vocabularyStore] query in
                do {
                    guard try vocabularyStore.markLearning(query: query) != nil else {
                        return "还没有这条查词历史，请先查询一次。"
                    }
                    return "已加入不会单词 · 会在考核里出现"
                } catch {
                    if let localizedError = error as? LocalizedError,
                       let description = localizedError.errorDescription {
                        return "加入不会单词失败：\(description)"
                    }
                    return "加入不会单词失败。"
                }
            },
            vocabularyAction: { [openVocabularyAction] in
                openVocabularyAction()
            },
            reviewAction: { [startReviewAction] in
                startReviewAction()
            }
        )
    }

    private func presentLookupFailure(
        query: String,
        message: String,
        suggestions: [LookupSuggestion]
    ) {
        let onlineFallbackAction: (@MainActor (String) -> Void)?
        if shouldAllowOnlineLookup() {
            onlineFallbackAction = { @MainActor [weak self] query in
                guard let self else {
                    return
                }
                self.handleOnlineFallback(query)
            }
        } else {
            onlineFallbackAction = nil
        }

        resultWindowController.showFailure(
            title: "没有找到释义",
            message: message,
            query: query,
            suggestions: suggestions,
            suggestionAction: { [weak self] term in
                self?.handleSelection(term)
            },
            onlineFallbackAction: onlineFallbackAction
        )
    }

    private func handleOnlineFallback(_ query: String) {
        guard shouldAllowOnlineLookup() else {
            presentLookupFailure(
                query: query,
                message: "设置里没有开启在线补查。普通联想和相似词仍然只在本地完成。",
                suggestions: suggestions(for: query)
            )
            return
        }

        guard let onlineLookup else {
            presentLookupFailure(
                query: query,
                message: "在线补查服务还没有初始化。",
                suggestions: suggestions(for: query)
            )
            return
        }

        resultWindowController.showLoading(
            title: "在线补查",
            message: "正在查询在线词源：\(query)"
        )

        Task { [weak self, onlineLookup] in
            do {
                let result = try await onlineLookup.lookup(query)
                await MainActor.run {
                    self?.presentLookupResult(result)
                }
            } catch {
                await MainActor.run {
                    self?.presentLookupFailure(
                        query: query,
                        message: self?.userFacingMessage(for: error) ?? "在线补查失败。",
                        suggestions: self?.suggestions(for: query) ?? []
                    )
                    NSSound.beep()
                }
            }
        }
    }

    private func recordLookupStatus(result: LookupResult) -> String {
        do {
            let entry = try vocabularyStore.recordLookup(query: result.query, definition: result.definition)
            var parts = ["\(result.sourceName)释义"]
            if result.lookupTerm.localizedCaseInsensitiveCompare(result.query) != .orderedSame {
                parts.append("按 \(result.lookupTerm) 查询")
            }
            parts.append("已记录历史")
            if entry.isLearning {
                parts.append("不会单词")
            }
            return parts.joined(separator: " · ")
        } catch {
            var parts = ["\(result.sourceName)释义"]
            if result.lookupTerm.localizedCaseInsensitiveCompare(result.query) != .orderedSame {
                parts.append("按 \(result.lookupTerm) 查询")
            }
            parts.append("历史记录保存失败")
            return parts.joined(separator: " · ")
        }
    }

    private func historyQueries() -> [String] {
        vocabularyStore.allEntries().map(\.query)
    }
}
