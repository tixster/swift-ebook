import EBOOKCore
import EBOOKMarkdown

/// Plan destinations before rendering so forward links and merged continuations use the same names.
struct MarkdownExport {
    let groups: [[EBOOK.Document]]
    private let borders: ChapterTitleBorders
    private var files: [String: String] = [:]
    private var anchors: [String: [String: String]] = [:]

    init(_ book: EBOOK, splitting: EBOOK.ChapterSplittingStrategy, directory: Bool) {
        var chapters = book.chapterGroups(splitting: splitting)
        borders = ChapterTitleBorders(book)
        var references: [String: Set<String>] = [:]
        func collectLinks(_ doc: EBOOK.Document) {
            for link in doc.root.assetLinks(in: doc.path) where link.attribute == "href" && !link.illustration {
                if case let .local(path, fragment) = PublicationURL.linkDestination(link.href, relativeTo: link.base) {
                    references[path, default: []].insert(fragment ?? "")
                }
            }
        }
        for doc in chapters.joined() { collectLinks(doc) }
        // EPUB notes often live outside the linear spine. Keep their text and return links accessible.
        for doc in book.documents where doc.readingOrder != .linear && references[doc.path] != nil {
            let notes = doc.root.descendants().contains { element in
                let roles = (element.attributes["epub:type"] ?? "") + " " + (element.attributes["role"] ?? "")
                return roles.split(separator: " ").contains {
                    ["footnote", "endnote", "footnotes", "endnotes", "doc-footnote", "doc-endnote"].contains($0)
                }
            }
            if notes {
                chapters.append([doc])
                collectLinks(doc)
            }
        }
        groups = chapters
        let width = max(3, String(groups.count).count)
        var used = Set<String>()
        for (index, group) in groups.enumerated() {
            if directory { used.removeAll(keepingCapacity: true) }
            let digits = String(index + 1)
            let name = "chapter-" + String(repeating: "0", count: width - digits.count) + digits
            for (offset, doc) in group.enumerated() {
                files[doc.path] = directory ? name + ".md" : ""
                var ids: [String: String] = [:]
                for id in doc.root.descendants().compactMap(\.id) where !id.isEmpty {
                    let safe = PublicationXML.isNCName(id) ? id : name + "-anchor"
                    ids[id] = EBOOK.allocateID(safe, used: &used)
                }
                // A stale fragment still has a usable destination at the start of its document.
                if !directory || offset > 0, references[doc.path]?.contains(where: { ids[$0] == nil }) == true {
                    let start = offset == 0 ? name : name + "-part-\(offset + 1)"
                    ids[""] = EBOOK.allocateID(start, used: &used)
                }
                anchors[doc.path] = ids
            }
        }
    }

    func filename(for document: EBOOK.Document) -> String? { files[document.path] }

    func chapter(
        _ group: [EBOOK.Document],
        image: (String, String) throws -> String
    ) rethrows -> EBOOKMarkdown.Chapter {
        let first = group[0]
        var chapter = EBOOKMarkdown.Chapter(title: first.title, content: [])
        chapter.id = first.id
        for (index, doc) in group.enumerated() {
            let ids = anchors[doc.path] ?? [:]
            func convert(_ node: EBOOK.Node, parent: String) throws -> EBOOKMarkdown.Node {
                guard let e = node.element else { return .text(node.text) }
                let base = resolveBase(e.attributes["xml:base"], from: parent)
                var attrs = e.attributes
                attrs["id"] = e.id.flatMap { ids[$0] }
                attrs["xml:id"] = nil
                attrs["xml:base"] = nil
                if e.localName == "img" || e.localName == "image" {
                    if let src = attrs["src"] ?? attrs["href"] ?? attrs["xlink:href"] {
                        attrs["src"] = try image(src, base)
                    }
                    attrs["href"] = nil
                    attrs["xlink:href"] = nil
                    return .element(.init("img", attributes: attrs))
                }
                if e.localName == "a", let href = attrs["href"],
                    case let .local(target, fragment) = PublicationURL.linkDestination(href, relativeTo: base),
                    let file = files[target]
                {
                    let anchor = anchors[target]?[fragment ?? ""] ?? anchors[target]?[""]
                    let sameFile = files[doc.path] == file && anchor != nil
                    attrs["href"] = (sameFile ? "" : file) + (anchor.map(fragmentHref) ?? "")
                }
                return .element(
                    .init(
                        e.localName,
                        attributes: attrs,
                        children: try e.children.map {
                            try convert($0, parent: base)
                        }
                    )
                )
            }
            let head = doc.root[child: .head]
            let body = doc.root[child: .body]
            let base = resolveBase(head?[child: "base"]?.attributes["href"], from: doc.path)
            let bodyBase = resolveBase(
                body?.attributes["xml:base"],
                from: resolveBase(doc.root.attributes["xml:base"], from: base)
            )
            var nodes = try doc.content.map { try convert($0, parent: bodyBase) }
            if borders.applies(to: doc), let i = doc.content.firstIndex(where: { $0.element != nil }) {
                nodes.insert(.element(.init("hr")), at: i + 1)
            }
            let starts = [ids[""], doc.root.id.flatMap { ids[$0] }, body?.id.flatMap { ids[$0] }]
            let markers = starts.compactMap { $0 }.map {
                EBOOKMarkdown.Node.element(.init("a", attributes: ["id": $0]))
            }
            if index == 0 {
                chapter.content = markers + nodes
            } else {
                chapter.content.append(.element(.init("section", children: markers + nodes)))
            }
        }
        return chapter
    }

    private func resolveBase(_ href: String?, from parent: String) -> String {
        guard let href,
            case let .local(base, _) = PublicationURL.linkDestination(href, relativeTo: parent, allowDirectory: true)
        else { return parent }
        return base
    }
}
