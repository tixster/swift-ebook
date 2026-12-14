public import EBOOKCore
import EPUB
import FB2

/// A position within one edition. Store it with the publication identifier.
/// The UTF-16 offset starts at the fragment's first text, or at the chapter start.
public struct BookLocator: Codable, Hashable, Sendable {
    public let chapterID: String
    public let fragment: String?
    public let textOffset: Int

    public init(chapterID: String, fragment: String? = nil, textOffset: Int = 0) {
        self.chapterID = chapterID
        self.fragment = fragment
        self.textOffset = textOffset
    }
}

extension EBOOK.Reader {
    public struct ContentsItem: Equatable, Sendable {
        public let title: String
        /// Nil for headings or targets outside the primary reading order.
        public let locator: BookLocator?
        public let children: [ContentsItem]
    }

    public enum LocationError: Error, Equatable {
        case unknownFragment(String)
        case invalidOffset(Int)
    }

    public func chapter(id: String) throws -> EBOOK.Document {
        try chapters.chapter(at: chapters.index(of: id))
    }

    public func nextChapter(after id: String) throws -> EBOOK.Document? {
        let index = try chapters.index(of: id) + 1
        return index < chapters.count ? try chapters.chapter(at: index) : nil
    }

    public func previousChapter(before id: String) throws -> EBOOK.Document? {
        let index = try chapters.index(of: id) - 1
        return index >= 0 ? try chapters.chapter(at: index) : nil
    }

    /// Preserves EPUB navigation hierarchy and nested FB2 sections.
    public func tableOfContents() throws -> [ContentsItem] {
        switch source {
        case let .epub(book):
            let ids = Set(chapters.ids)
            func item(_ entry: EPUB.NavigationItem) -> ContentsItem {
                let locator = entry.target.flatMap { target -> BookLocator? in
                    guard let id = target.resource?.id, ids.contains(id) else { return nil }
                    return BookLocator(chapterID: id, fragment: target.fragment)
                }
                return ContentsItem(title: entry.title, locator: locator, children: entry.children.map(item))
            }
            return try book.tableOfContents().map(item)
        case let .fb2(book):
            return try chapters.ids.enumerated().map { index, id in
                try book.readChapter(index) { section in
                    func item(_ node: PublicationXML.Element, number: String, root: Bool = false) -> ContentsItem {
                        let namespace = XMLNamespace.fictionBook
                        let title = node.first("title", in: namespace)?.text ?? "Chapter \(number)"
                        let locator =
                            root
                            ? BookLocator(chapterID: id)
                            : node.attributes["id"].map {
                                BookLocator(chapterID: id, fragment: $0)
                            }
                        let children = node.all("section", in: namespace).enumerated().map {
                            item($1, number: "\(number).\($0 + 1)")
                        }
                        return ContentsItem(title: title, locator: locator, children: children)
                    }
                    return item(section, number: String(index + 1), root: true)
                }
            }
        }
    }

    /// Resolves a bookmark to its chapter and an absolute UTF-16 offset in plainText().
    public func resolve(_ locator: BookLocator) throws -> (chapter: EBOOK.Document, textOffset: Int) {
        let position = try resolvedPosition(locator)
        return (position.chapter, position.textOffset)
    }

    private func resolvedPosition(
        _ locator: BookLocator
    ) throws -> (chapter: EBOOK.Document, textOffset: Int, length: Int) {
        let document = try chapter(id: locator.chapterID)
        let projection = DocumentText(document.root, fragment: locator.fragment)
        if let fragment = locator.fragment, projection.fragmentOffset == nil {
            throw LocationError.unknownFragment(fragment)
        }
        let base = projection.fragmentOffset ?? 0
        let text = projection.value
        guard locator.textOffset >= 0, locator.textOffset <= text.utf16.count - base,
            String.Index(utf16Offset: base + locator.textOffset, in: text).samePosition(in: text) != nil
        else { throw LocationError.invalidOffset(locator.textOffset) }
        return (document, base + locator.textOffset, text.utf16.count)
    }

    /// Fraction in 0...1, weighting each chapter equally without opening other chapters.
    public func progress(at locator: BookLocator) throws -> Double {
        let position = try resolvedPosition(locator)
        let index = try chapters.index(of: locator.chapterID)
        let length = position.length
        return (Double(index) + Double(position.textOffset) / Double(max(length, 1))) / Double(chapters.count)
    }
}

extension EBOOK.Reader {
    /// Resolves a chapter-relative EPUB link or a book-wide FB2 fragment.
    /// External URLs, non-linear targets and missing anchors return nil.
    public func resolveLink(_ href: String, from chapterID: String) throws -> BookLocator? {
        _ = try chapters.index(of: chapterID)
        switch source {
        case let .epub(book):
            let source = try chapter(id: chapterID)
            var base = source.path
            if let custom = source.root[child: .head]?[child: .base]?.attributes["href"] {
                guard
                    case let .local(path, _) = PublicationURL.linkDestination(
                        custom,
                        relativeTo: base,
                        allowDirectory: true
                    )
                else { return nil }
                base = path
            }
            guard case let .local(path, fragment) = PublicationURL.linkDestination(href, relativeTo: base),
                let target = book.resources.first(where: {
                    guard case let .archive(candidate) = $0.location else { return false }
                    return candidate.utf8.elementsEqual(path.utf8)
                }), chapters.ids.contains(target.id)
            else { return nil }
            guard let fragment, !fragment.isEmpty else { return BookLocator(chapterID: target.id) }
            let document = target.id == chapterID ? source : try chapter(id: target.id)
            guard DocumentText(document.root, fragment: fragment).fragmentOffset != nil else { return nil }
            return BookLocator(chapterID: target.id, fragment: fragment)
        case let .fb2(book):
            guard href.hasPrefix("#"),
                case let .local(_, fragment?) = PublicationURL.linkDestination(href, relativeTo: "_"),
                !fragment.isEmpty
            else { return nil }
            for (index, id) in chapters.ids.enumerated() {
                if try book.readChapter(index, transform: { $0.path { $0.matchesID(fragment) } != nil }) {
                    return BookLocator(chapterID: id, fragment: fragment)
                }
            }
            return nil
        }
    }

    /// Resolves a footnote or endnote, including targets outside primary chapters.
    public func resolveNote(_ reference: RichText.Inline, from chapterID: String) throws -> ResolvedNote {
        _ = try chapters.index(of: chapterID)
        switch source {
        case let .epub(book): return try book.resolveNote(reference, from: chapterID)
        case let .fb2(book): return try book.resolveNote(reference)
        }
    }

    public func resolveNote(_ href: String, from chapterID: String) throws -> ResolvedNote {
        try resolveNote(.init(.link, attributes: ["href": href]), from: chapterID)
    }

    /// Returns a character-limited preview without loading subsequent chapters once full.
    public func preview(maxCharacters: Int = 500) throws -> String {
        guard maxCharacters > 0 else { return "" }
        var preview = ""
        var remaining = maxCharacters
        for index in chapters.ids.indices {
            try Task.checkCancellation()
            let text = try chapters.chapter(at: index).plainText()
            guard !text.isEmpty else { continue }
            if !preview.isEmpty {
                if remaining < 2 { break }
                preview.append("\n")
                remaining -= 1
            }
            let part = text.prefix(remaining)
            preview += part
            remaining -= part.count
            if remaining == 0 { break }
        }
        return preview
    }

    /// Measures UTF-16 text progress across all primary chapters. Reads each chapter once.
    public func textProgress(at locator: BookLocator) throws -> Double {
        let current = try chapters.index(of: locator.chapterID)
        let position = try resolvedPosition(locator)
        var offset = position.textOffset
        var total = position.length
        for index in chapters.ids.indices where index != current {
            try Task.checkCancellation()
            let length = try chapters.chapter(at: index).plainText().utf16.count
            if index < current { offset += length }
            total += length
        }
        return Double(offset) / Double(max(total, 1))
    }
}
