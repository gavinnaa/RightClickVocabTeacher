import Foundation

public struct VocabularyEntry: Codable, Equatable, Identifiable, Sendable {
    public let id: UUID
    public var query: String
    public var normalizedQuery: String
    public var definition: String
    public var lookupCount: Int
    public var createdAt: Date
    public var updatedAt: Date
    public var lastLookupAt: Date
    public var isLearning: Bool
    public var correctStreak: Int
    public var lastReviewedAt: Date?
    public var nextReviewAt: Date?

    public init(
        id: UUID = UUID(),
        query: String,
        normalizedQuery: String,
        definition: String,
        lookupCount: Int,
        createdAt: Date,
        updatedAt: Date,
        lastLookupAt: Date,
        isLearning: Bool = false,
        correctStreak: Int = 0,
        lastReviewedAt: Date? = nil,
        nextReviewAt: Date? = nil
    ) {
        self.id = id
        self.query = query
        self.normalizedQuery = normalizedQuery
        self.definition = definition
        self.lookupCount = lookupCount
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.lastLookupAt = lastLookupAt
        self.isLearning = isLearning
        self.correctStreak = correctStreak
        self.lastReviewedAt = lastReviewedAt
        self.nextReviewAt = nextReviewAt
    }
}
