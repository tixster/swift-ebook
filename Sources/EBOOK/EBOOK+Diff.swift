public import EBOOKCore

extension EBOOK {
    public struct BookDiff: Sendable {
        public struct ParagraphChange: Sendable {
            public let chapterID: String
            /// Zero-based paragraph insertions and removals.
            public let changes: CollectionDifference<String>
        }

        public let addedChapters: [String]
        public let removedChapters: [String]
        public let modifiedChapters: [String]
        public let modifiedParagraphs: [ParagraphChange]
        public let metadataChanges: [PublicationMetadata.Field]
        public var metadataChanged: Bool { original.metadata != revision.metadata }
        public var resourcesChanged: Bool { original.resources != revision.resources }
        public var orderChanged: Bool { original.chapters.map(\.id) != revision.chapters.map(\.id) }
        public var isEmpty: Bool { original.matchesEdition(revision) }
        fileprivate let original: EBOOK
        fileprivate let revision: EBOOK
    }

    public enum DiffError: Error { case differentBase }

    private func matchesEdition(_ other: Self) -> Bool {
        metadata == other.metadata && documents == other.documents && resources == other.resources
            && navigation == other.navigation && pathLayout == other.pathLayout
            && coverResourceID == other.coverResourceID && coverAttributes == other.coverAttributes
            && pageProgressionDirection == other.pageProgressionDirection
            && globalStylesheetIDs == other.globalStylesheetIDs
    }

    /// Compute changes from this edition to the supplied revision, matching chapters by ID.
    public func diff(from revision: Self) throws -> BookDiff {
        try validateOptimizationInputs()
        try revision.validateOptimizationInputs()
        let before = Dictionary(uniqueKeysWithValues: chapters.map { ($0.id, $0) })
        let after = Set(revision.chapters.map(\.id))
        var modified: [String] = []
        var edits: [BookDiff.ParagraphChange] = []
        func paragraphs(_ document: Document) -> [String] {
            document.plainText().split(separator: "\n").map(String.init)
        }
        for chapter in revision.chapters {
            guard let old = before[chapter.id], old != chapter else { continue }
            modified.append(chapter.id)
            let changes = paragraphs(chapter).difference(from: paragraphs(old))
            if !changes.isEmpty { edits.append(.init(chapterID: chapter.id, changes: changes)) }
        }
        return .init(
            addedChapters: revision.chapters.map(\.id).filter { before[$0] == nil },
            removedChapters: chapters.map(\.id).filter { !after.contains($0) },
            modifiedChapters: modified,
            modifiedParagraphs: edits,
            metadataChanges: PublicationMetadata.Field.allCases.filter { metadata[$0] != revision.metadata[$0] },
            original: self,
            revision: revision
        )
    }

    /// In-memory diffs retain both value snapshots so even non-text changes can be applied exactly.
    public func applying(_ diff: BookDiff) throws -> Self {
        guard matchesEdition(diff.original) else { throw DiffError.differentBase }
        return diff.revision
    }
}
