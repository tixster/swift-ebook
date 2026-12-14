import EBOOKCore

#if canImport(FoundationEssentials)
    import FoundationEssentials
#else
    import Foundation
#endif

extension EBOOK {
    public enum ChapterEditError: Error, Equatable {
        case lastChapter
        case invalidIndex(Int)
        case chapterInUse(String)
        case invalidSelection
        case unsupportedMarkup(String)
    }

    private func chapterIndex(_ id: String) throws -> Int {
        guard let index = documents.firstIndex(where: { $0.id.utf8.elementsEqual(id.utf8) }) else {
            throw Failure.unknownDocument(id)
        }
        guard documents[index].readingOrder == .linear else { throw Failure.invalidDocument(id) }
        return index
    }

    /// Updates the navigation label and XHTML title. Preserves custom navigation labels and distinct headings.
    public func renamingChapter(id: String, title: String) throws -> Self {
        guard title.contains(where: { !$0.isWhitespace }) else { throw Failure.missingField("title") }
        _ = try chapterIndex(id)
        return try editingChapter(id: id) { chapter in
            if var head = chapter.root[child: .head] {
                var node = head[child: .title] ?? Element("title")
                node.children = [.text(title)]
                head[child: .title] = node
                chapter.root[child: .head] = head
            }
            if var body = chapter.root[child: .body],
                let first = body.children.firstIndex(where: { $0.element != nil }),
                var heading = body.children[first].element
            {
                if heading.tag == .h1, heading.children == [.text(chapter.title)] {
                    heading.children = [.text(title)]
                } else if heading.tag == .header, var nested = heading[child: .h1],
                    nested.children == [.text(chapter.title)]
                {
                    nested.children = [.text(title)]
                    heading[child: .h1] = nested
                }
                body.children[first] = .element(heading)
                chapter.root[child: .body] = body
            }
            chapter.title = title
        }
    }

    /// Moves a primary chapter to a zero-based position, leaving supplementary slots in place.
    public func reorderingChapter(id: String, to index: Int) throws -> Self {
        let source = try chapterIndex(id)
        let slots = documents.indices.filter { documents[$0].readingOrder == .linear }
        guard slots.indices.contains(index) else { throw ChapterEditError.invalidIndex(index) }
        guard slots[index] != source else { return self }
        var order = slots.filter { $0 != source }
        order.insert(source, at: index)
        var copy = self
        for (slot, original) in zip(slots, order) { copy.documents[slot] = documents[original] }
        let ranks = Dictionary(
            order.enumerated().map { (Array(documents[$1].path.utf8), $0) },
            uniquingKeysWith: { first, _ in first }
        )
        func sortedContents(_ entries: [NavigationItem]) -> [NavigationItem] {
            var result = entries
            var positions: [Int] = []
            var ranked: [(Int, NavigationItem)] = []
            for i in entries.indices {
                result[i].children = sortedContents(entries[i].children)
                if let path = entries[i].localPath, let rank = ranks[Array(path.utf8)] {
                    positions.append(i)
                    ranked.append((rank, result[i]))
                }
            }
            for (i, entry) in zip(positions, ranked.sorted(by: { $0.0 < $1.0 })) { result[i] = entry.1 }
            return result
        }
        copy.navigation = sortedContents(navigation)
        return copy
    }

    /// Removes a primary chapter and promotes surviving navigation children. Keeps all assets.
    public func removingChapter(id: String) throws -> Self {
        let index = try chapterIndex(id)
        guard chapters.count > 1 else { throw ChapterEditError.lastChapter }
        var copy = self
        let path = copy.documents.remove(at: index).path
        func targetsChapter(_ link: AssetLink) -> Bool { link.path?.utf8.elementsEqual(path.utf8) == true }
        for doc in copy.documents where doc.root.assetLinks(in: doc.path).contains(where: targetsChapter) {
            throw ChapterEditError.chapterInUse(id)
        }
        for resource in resources where resource.mediaType.isStylesheet {
            if case let .file(base, bytes) = resource.source,
                AssetLink.css(String(decoding: bytes, as: UTF8.self), base: base).contains(where: targetsChapter)
            {
                throw ChapterEditError.chapterInUse(id)
            }
        }
        func keep(_ item: NavigationItem) -> [NavigationItem] {
            var item = item
            item.children = item.children.flatMap(keep)
            return item.localPath?.utf8.elementsEqual(path.utf8) == true ? item.children : [item]
        }
        copy.navigation = navigation.flatMap(keep)
        return copy
    }

    /// Joins linear XHTML chapters in the given order at the first chapter's position.
    /// Rejects ambiguous anchors, scripts, and custom base URLs.
    public func mergingChapters(ids: [String]) throws -> Self {
        guard ids.count >= 2, Set(ids).count == ids.count else { throw ChapterEditError.invalidSelection }
        let indices = try ids.map(chapterIndex)
        let first = indices[0]
        let destination = documents[first].path
        var used = Set<String>()
        for index in indices {
            let doc = documents[index]
            guard doc.mediaType == .xhtml, doc.root[child: .body] != nil,
                !doc.properties.contains(.scripted)
            else { throw ChapterEditError.unsupportedMarkup(doc.id) }
            for node in doc.root.descendants() {
                guard node.tag != .base, node.tag != .script, node.attributes[.xmlBase] == nil else {
                    throw ChapterEditError.unsupportedMarkup(doc.id)
                }
                if let anchor = node.id, !used.insert(anchor).inserted { throw Failure.duplicateID(anchor) }
            }
        }
        var anchors: [[UInt8]: String] = [:]
        for index in indices.dropFirst() {
            let doc = documents[index]
            anchors[Array(doc.path.utf8)] = doc.root[child: .body]?.id ?? Self.allocateID(doc.id, used: &used)
        }
        func redirect(_ href: String, from base: String, to output: String) -> String? {
            guard case let .local(path, fragment) = PublicationURL.linkDestination(href, relativeTo: base) else {
                return nil
            }
            let anchor = anchors[Array(path.utf8)]
            guard anchor != nil || !base.utf8.elementsEqual(output.utf8) else { return nil }
            var suffix = String(href.drop(while: { $0 != "?" && $0 != "#" }))
            if let anchor, fragment?.isEmpty != false {
                suffix = String(suffix.prefix { $0 != "#" }) + fragmentHref(anchor)
            }
            let target = anchor == nil ? path : destination
            if target.utf8.elementsEqual(output.utf8), suffix.hasPrefix("#") { return suffix }
            return PublicationURL.href(for: target, relativeTo: output) + suffix
        }
        var copy = self
        for i in documents.indices {
            let doc = documents[i]
            if doc.root.descendants().contains(where: { $0.tag == .base || $0.attributes[.xmlBase] != nil }) {
                if doc.root.assetLinks(in: doc.path).contains(where: { link in
                    guard let path = link.path else { return false }
                    return anchors[Array(path.utf8)] != nil
                }) {
                    throw ChapterEditError.unsupportedMarkup(doc.id)
                }
                continue
            }
            let output = anchors[Array(doc.path.utf8)] == nil ? doc.path : destination
            copy.documents[i].root.rewriteLinks { redirect($0, from: doc.path, to: output) }
        }
        var joined = copy.documents[first]
        var content = joined.content
        for i in indices.dropFirst() {
            let doc = copy.documents[i]
            guard var body = doc.root[child: .body] else { throw Failure.invalidDocument(doc.id) }
            body.name = "div"
            if body.id == nil { body.attributes["id"] = anchors[Array(doc.path.utf8)] }
            for (key, value) in doc.root.attributes where key == "lang" || key == "xml:lang" || key.hasPrefix("xmlns") {
                if body.attributes[key] == nil { body.attributes[key] = value }
            }
            if let id = doc.root.id { content.append(.element(.init("span", attributes: ["id": id]))) }
            content.append(.element(body))
            if joined.root[child: .head] == nil {
                joined.root.children.insert(
                    .element(.init("head", children: [.element(.init("title", text: joined.title))])),
                    at: 0
                )
            }
            for node in doc.root[child: .head]?.elements ?? [] where node.tag == .link || node.tag == .style {
                if joined.root[child: .head]?.elements.contains(node) != true {
                    joined.root[child: .head]?.children.append(.element(node))
                }
            }
            for property in doc.properties where !joined.properties.contains(property) {
                joined.properties.append(property)
            }
        }
        joined.content = content
        copy.documents[first] = joined
        for index in indices.dropFirst().sorted(by: >) { copy.documents.remove(at: index) }
        func update(_ item: NavigationItem) -> [NavigationItem] {
            var item = item
            item.children = item.children.flatMap(update)
            if let href = item.target, let revised = redirect(href, from: "_", to: "_") {
                if !href.contains("#") { return item.children }
                item.target = revised
            }
            return [item]
        }
        copy.navigation = navigation.flatMap(update)
        for i in resources.indices where resources[i].mediaType.isStylesheet {
            guard case let .file(path, bytes) = resources[i].source, let css = String(data: bytes, encoding: .utf8)
            else { continue }
            let updated = AssetLink.rewriteCSS(css) { redirect($0, from: path, to: path) }
            if updated != css { copy.resources[i].source = .file(path: path, data: Data(updated.utf8)) }
        }
        return copy
    }
}

private extension EBOOK.NavigationItem {
    var localPath: String? {
        guard let target, case let .local(path, _) = PublicationURL.linkDestination(target, relativeTo: "_") else {
            return nil
        }
        return path
    }
}
