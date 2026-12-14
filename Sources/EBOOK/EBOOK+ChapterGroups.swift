import EBOOKCore

extension EBOOK {
    /// Selects boundaries between consecutive linear documents. A document is never split internally.
    public enum ChapterSplittingStrategy: String, Sendable {
        /// Follow navigation and keep independent headings, navigation pages and fixed pages separate.
        case automatic
        /// Start a chapter at every linear document.
        case readingOrder = "reading-order"
        /// Continue a chapter up to the next document targeted by the table of contents.
        case tableOfContents = "table-of-contents"
    }

    /// Group documents without changing their paths, link bases or reading order.
    /// With no usable navigation each document remains independent.
    public func chapterGroups(splitting strategy: ChapterSplittingStrategy = .automatic) -> [[Document]] {
        let linear = chapters
        guard strategy != .readingOrder else { return linear.map { [$0] } }
        var starts = Set<String>()
        var pending = navigation
        while let item = pending.popLast() {
            pending += item.children
            if let target = item.target,
                case let .local(path, _) = PublicationURL.linkDestination(target, relativeTo: "_")
            {
                starts.insert(path)
            }
        }
        var groups: [[Document]] = []
        var inChapter = false
        for document in linear {
            let listed = starts.contains(document.path)
            let separate = strategy == .automatic && (document.fixedPage || document.properties.contains(.navigation))
            if !inChapter || listed || separate || (strategy == .automatic && document.startsWithHeading) {
                groups.append([document])
            } else {
                groups[groups.count - 1].append(document)
            }
            inChapter = !separate && (listed || inChapter)
        }
        return groups
    }
}

extension EBOOK.Document {
    private var firstBlock: EBOOK.Element? {
        var nodes = content
        while let first = nodes.first(where: { $0.element != nil || !$0.text.allSatisfy(\.isWhitespace) })?.element {
            switch first.localName {
            case "div", "section", "article", "header", "main", "nav": nodes = first.children
            default: return first
            }
        }
        return nil
    }

    fileprivate var startsWithHeading: Bool { firstBlock?.localName == "h1" }
}
