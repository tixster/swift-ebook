#if canImport(FoundationEssentials)
    public import FoundationEssentials
#else
    public import Foundation
#endif

extension EBOOK {
    public struct Statistics: Sendable, Equatable {
        public internal(set) var wordCount = 0
        public internal(set) var characterCount = 0
        public internal(set) var paragraphCount = 0
        public internal(set) var chapterCount = 0
        public internal(set) var illustrationCount = 0

        /// Seconds at 200 words per minute.
        public var estimatedReadingTime: TimeInterval { readingTime(wordsPerMinute: 200) }
        public func readingTime(wordsPerMinute: Int) -> TimeInterval {
            Double(wordCount) * 60 / Double(max(1, wordsPerMinute))
        }
    }

    /// Counts primary chapters, including the blank lines separating their visible text.
    public var statistics: Statistics {
        var total = Statistics()
        for chapter in chapters {
            let item = chapter.statistics
            if total.characterCount > 0 && item.characterCount > 0 { total.characterCount += 2 }
            total.chapterCount += 1
            total.characterCount += item.characterCount
            total.wordCount += item.wordCount
            total.paragraphCount += item.paragraphCount
            total.illustrationCount += item.illustrationCount
        }
        return total
    }
}

extension EBOOK.Document {
    /// Counts runs of Unicode letters and numbers, literal paragraphs, and visible image occurrences.
    public var statistics: EBOOK.Statistics {
        let projection = DocumentText(root)
        var count = 0
        var inside = false
        for character in projection.value {
            let word = character.isLetter || character.isNumber
            if word && !inside { count += 1 }
            inside = word
        }
        return .init(
            wordCount: count,
            characterCount: projection.value.count,
            paragraphCount: projection.paragraphs,
            chapterCount: 1,
            illustrationCount: projection.illustrations
        )
    }
}
