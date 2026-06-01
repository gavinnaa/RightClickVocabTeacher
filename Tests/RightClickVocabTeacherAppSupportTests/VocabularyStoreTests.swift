import Foundation
import Testing
@testable import RightClickVocabTeacherAppSupport

@Suite("VocabularyStore")
@MainActor
struct VocabularyStoreTests {
    @Test("records lookup history and persists entries")
    func recordsLookupHistoryAndPersistsEntries() throws {
        var now = Date(timeIntervalSince1970: 1_800_000_000)
        let storageURL = temporaryStorageURL()
        let store = VocabularyStore(storageURL: storageURL, dateProvider: { now })

        try store.recordLookup(query: "Apple", definition: "A fruit.")
        now = now.addingTimeInterval(60)
        let updatedEntry = try store.recordLookup(query: "apple", definition: "A round fruit.")

        #expect(updatedEntry.lookupCount == 2)
        #expect(updatedEntry.query == "apple")
        #expect(updatedEntry.definition == "A round fruit.")
        #expect(store.allEntries().count == 1)

        let reloadedStore = VocabularyStore(storageURL: storageURL, dateProvider: { now })
        let reloadedEntry = try #require(reloadedStore.allEntries().first)

        #expect(reloadedEntry.lookupCount == 2)
        #expect(reloadedEntry.normalizedQuery == "apple")
    }

    @Test("marks learning words as due immediately")
    func marksLearningWordsAsDueImmediately() throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let store = VocabularyStore(storageURL: temporaryStorageURL(), dateProvider: { now })

        try store.recordLookup(query: "resilient", definition: "Able to recover quickly.")
        let learningEntry = try #require(try store.markLearning(query: "RESILIENT"))

        #expect(learningEntry.isLearning)
        #expect(learningEntry.correctStreak == 0)
        #expect(learningEntry.nextReviewAt == now)
        #expect(store.dueLearningEntries(now: now).map(\.query) == ["resilient"])
    }

    @Test("schedules review based on remembered answers")
    func schedulesReviewBasedOnRememberedAnswers() throws {
        var now = Date(timeIntervalSince1970: 1_800_000_000)
        let store = VocabularyStore(storageURL: temporaryStorageURL(), dateProvider: { now })

        try store.recordLookup(query: "diligent", definition: "Careful and hard-working.")
        try store.markLearning(query: "diligent")

        let firstReview = try #require(try store.recordReview(query: "diligent", remembered: true))
        #expect(firstReview.isLearning)
        #expect(firstReview.correctStreak == 1)
        #expect(firstReview.nextReviewAt == now.addingTimeInterval(24 * 60 * 60))

        now = now.addingTimeInterval(2 * 24 * 60 * 60)
        let secondReview = try #require(try store.recordReview(query: "diligent", remembered: true))
        #expect(secondReview.correctStreak == 2)
        #expect(secondReview.nextReviewAt == now.addingTimeInterval(3 * 24 * 60 * 60))

        now = now.addingTimeInterval(4 * 24 * 60 * 60)
        let masteredEntry = try #require(try store.recordReview(query: "diligent", remembered: true))
        #expect(!masteredEntry.isLearning)
        #expect(masteredEntry.correctStreak == 3)
        #expect(masteredEntry.nextReviewAt == nil)
    }

    @Test("resets review streak when the answer is not remembered")
    func resetsReviewStreakWhenAnswerIsNotRemembered() throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let store = VocabularyStore(storageURL: temporaryStorageURL(), dateProvider: { now })

        try store.recordLookup(query: "lucid", definition: "Clear.")
        try store.markLearning(query: "lucid")
        try store.recordReview(query: "lucid", remembered: true)
        let resetEntry = try #require(try store.recordReview(query: "lucid", remembered: false))

        #expect(resetEntry.isLearning)
        #expect(resetEntry.correctStreak == 0)
        #expect(resetEntry.nextReviewAt == now.addingTimeInterval(24 * 60 * 60))
    }

    private func temporaryStorageURL() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("RightClickVocabTeacherTests-\(UUID().uuidString)", isDirectory: true)
            .appendingPathComponent("vocabulary.json")
    }
}
