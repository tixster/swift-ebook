import EBOOKCore
import Foundation

/// Projects XML content into FB2's block and inline vocabulary.
final class FB2Projection {
    typealias Element = EBOOK.Element
    typealias Node = EBOOK.Node
    typealias Document = EBOOK.Document

    private struct DocumentLinks {
        let sectionID: String
        let anchors: [[UInt8]: String]
    }

    private struct ResourceLinks {
        let binaryID: String
        let mediaType: EBOOK.MediaType
    }

    private enum BodyGroup: Hashable {
        case main
        case notes
        case chapter(String)
    }

    private let documentLinks: [String: DocumentLinks]
    private let resourcesByPath: [String: ResourceLinks]
    private let resourcesByID: [String: ResourceLinks]
    let binaries: [(String, EBOOK.Resource, Data)]

    private let titleBorders: ChapterTitleBorders
    private let rule = Element(.p, text: BookBlock.fallbackRule, attributes: [.style: "text-align: center"])
    private let reporting: Bool
    private(set) var warnings: [EBOOK.ConversionWarning] = []

    private func warn(_ warning: EBOOK.ConversionWarning) {
        if reporting { warnings.append(warning) }
    }

    init(book: EBOOK, reporting: Bool = false) throws {
        guard !book.documents.isEmpty else { throw EBOOK.Failure.missingField("documents") }
        self.reporting = reporting
        titleBorders = ChapterTitleBorders(book)
        var used: Set<String> = []
        var ids: Set<String> = []
        var documentLinks: [String: DocumentLinks] = [:]
        for document in book.documents {
            guard ids.insert(document.id).inserted else { throw EBOOK.Failure.duplicateID(document.id) }
            guard documentLinks[document.path] == nil else { throw EBOOK.Failure.duplicatePath(document.path) }
            let bodyID = document.root[child: .body]?.id
            let sectionID = EBOOK.allocateID(Self.validID(bodyID ?? document.id, fallback: "section"), used: &used)
            var anchors: [[UInt8]: String] = [:]
            let elements = document.root.descendants()
            for rawID in elements.compactMap(\.id) {
                let key = Array(rawID.utf8)
                guard anchors[key] == nil else { continue }
                anchors[key] =
                    rawID == bodyID
                    ? sectionID : EBOOK.allocateID(Self.validID(rawID, fallback: "anchor"), used: &used)
            }
            // FB2 links cannot carry IDs. Return to the paragraph containing the reference.
            for paragraph in elements where paragraph.tag == .p {
                var target = paragraph.id.flatMap { anchors[Array($0.utf8)] }
                for child in paragraph.elements {
                    if child.tag == .br {
                        target = nil
                        continue
                    }
                    for element in child.descendants() {
                        guard let id = element.id else { continue }
                        let key = Array(id.utf8)
                        if target == nil { target = anchors[key] }
                        if element.tag == .a && element.attributes[.epubType] == "noteref" {
                            anchors[key] = target
                        }
                    }
                }
            }
            documentLinks[document.path] = .init(sectionID: sectionID, anchors: anchors)
        }
        var byPath: [String: ResourceLinks] = [:]
        var byID: [String: ResourceLinks] = [:]
        var binaries: [(String, EBOOK.Resource, Data)] = []
        for resource in book.resources {
            guard ids.insert(resource.id).inserted else { throw EBOOK.Failure.duplicateID(resource.id) }
            guard resource.mediaType != .css,
                !resource.properties.contains(.navigation),
                resource.mediaType != .ncx,
                case let .file(path, data) = resource.source
            else { continue }
            guard byPath[path] == nil, documentLinks[path] == nil else { throw EBOOK.Failure.duplicatePath(path) }
            let id = EBOOK.allocateID(Self.validID(resource.id, fallback: "resource"), used: &used)
            let link = ResourceLinks(binaryID: id, mediaType: resource.mediaType)
            byPath[path] = link
            byID[resource.id] = link
            binaries.append((id, resource, data))
        }
        self.documentLinks = documentLinks
        self.resourcesByPath = byPath
        self.resourcesByID = byID
        self.binaries = binaries
    }

    func bodies(for documents: [Document]) throws -> [Element] {
        var bodies: [BodyGroup: Element] = [:]
        var orderedGroups: [BodyGroup] = []
        var endnotes: [Node] = []
        for document in documents {
            var body = try self.body(for: document)
            let group: BodyGroup
            if document.readingOrder == .linear {
                group = .main
            } else if let name = body.attributes[.name], ["notes", "comments"].contains(name) {
                group = .notes
                body.attributes[.name] = "notes"
                extractEndnotes(from: document, body: &body, into: &endnotes)
            } else {
                group = .chapter(document.id)
            }
            if var destination = bodies[group] {
                let namespaces = body.attributes.filter {
                    $0.key.hasPrefix("xmlns") || $0.key == MarkupAttribute.xmlLang.rawValue
                }
                let sections = body.elements.filter { $0.tag == .section }.map { section -> Node in
                    var section = section
                    section.attributes.merge(namespaces) { local, _ in local }
                    if !section.name.contains(":"), section.attributes[.xmlns] == nil {
                        section.attributes[.xmlns] = XMLNamespace.fictionBook
                    }
                    return .element(section)
                }
                destination.children += sections
                bodies[group] = destination
            } else {
                orderedGroups.append(group)
                bodies[group] = body
            }
        }
        // FictionBook reserves section[2]/section in the notes body for endnotes.
        if var notes = bodies[.notes], !endnotes.isEmpty || notes.children.count > 1 {
            let first = notes.children.isEmpty ? [.element(Element(.emptyLine))] : notes.children
            notes.children = [.element(Element(.section, children: first))]
            if !endnotes.isEmpty { notes.children.append(.element(Element(.section, children: endnotes))) }
            bodies[.notes] = notes
        }
        let additional = orderedGroups.filter { $0 != .main }.compactMap { bodies[$0] }
        return bodies[.main].map { [$0] + additional } ?? additional
    }

    private func extractEndnotes(from document: Document, body: inout Element, into endnotes: inout [Node]) {
        let source = document.root[child: .body] ?? document.root
        if !roles(source).isDisjoint(with: ["endnotes", "rearnotes", "endnote", "rearnote"]) {
            endnotes += body.children
            body.children = []
        } else if var wrapper = body[child: .section] {
            let anchors = documentLinks[document.path]?.anchors ?? [:]
            let ids = Set(source.elements.compactMap { element -> String? in
                guard !roles(element).isDisjoint(with: ["endnote", "rearnote"]), let id = element.id else { return nil }
                return anchors[Array(id.utf8)]
            })
            wrapper.children.removeAll { node in
                guard let id = node.element?.id, ids.contains(id) else { return false }
                endnotes.append(node)
                return true
            }
            if wrapper.elements.allSatisfy({ $0.tag == .title }) {
                wrapper.children.append(.element(Element(.emptyLine)))
            }
            body.children = [.element(wrapper)]
        }
    }

    func body(for document: Document) throws -> Element {
        guard let links = documentLinks[document.path] else { throw EBOOK.Failure.invalidDocument(document.id) }
        let body = document.root[child: .body] ?? document.root
        let content: [Element]
        var titles =
            document.usesBodyTitle ? [] : [Element(.title, children: [.element(.init(.p, text: document.title))])]
        switch document.mediaType {
        case .svg:
            warn(.unsupportedElement(document: document.path, name: "svg"))
            content = [.init(.p, text: body[child: .desc]?.text ?? body[child: .title]?.text ?? document.title)]
        default:
            var nodes = body.children
            if var heading = takeTitle(
                from: &nodes,
                path: document.path,
                matching: document.usesBodyTitle ? nil : document.title
            ) {
                if titleBorders.applies(to: document) {
                    heading.children.append(.element(rule))
                }
                titles = [heading]
            }
            content = sectionContent(nodes, from: document.path)
        }
        let sectionAttributes = [MarkupAttribute.id.rawValue: links.sectionID]
        // A section beginning with a block image needs prose or another allowed block after it.
        var section = content
        let emitted = Set((titles + content).flatMap { $0.descendants().compactMap(\.id) } + [links.sectionID])
        for anchor in Set(links.anchors.values).subtracting(emitted).sorted() {
            let placeholder = Element(.p, attributes: [.id: anchor])
            if section.first?.tag == .section {
                section.append(Element(.section, children: [.element(placeholder)]))
            } else {
                section.append(placeholder)
            }
        }
        if section.isEmpty || (section.count == 1 && section[0].tag == .image) {
            section.append(Element(.emptyLine))
        }
        let bodyAttributes = [
            "name": document.readingOrder == .linear ? nil : (containsNotes(body) ? "notes" : document.title),
            MarkupAttribute.xmlLang.rawValue: body.attributes[.xmlLang] ?? document.root.attributes[.xmlLang]
                ?? document.root.attributes[.lang],
        ].compactMapValues { $0 }
        var seen: Set<String> = []
        func uniqueAnchors(_ element: Element) -> Element {
            var element = element
            if let id = element.id, !seen.insert(id).inserted {
                element.attributes[.id] = nil
                element.attributes[.xmlID] = nil
            }
            element.children = element.children.map { $0.element.map { .element(uniqueAnchors($0)) } ?? $0 }
            return element
        }
        let contents = uniqueAnchors(
            Element(.section, attributes: sectionAttributes, children: (titles + section).map(Node.element))
        )
        return Element(.body, attributes: bodyAttributes, children: [.element(contents)])
    }

    func image(resourceID: String) -> Element? {
        guard let resource = resourcesByID[resourceID], Self.supportsImage(resource.mediaType) else { return nil }
        return Element(.image, attributes: [.xlinkHref: fragmentHref(resource.binaryID)])
    }

    private func takeTitle(from nodes: inout [Node], path: String, matching title: String? = nil) -> Element? {
        guard let index = nodes.firstIndex(where: { $0.element != nil || $0.text.contains { !$0.isWhitespace } }),
            let heading = nodes[index].element
        else { return nil }
        let headings = heading.tag == .header ? heading.elements : [heading]
        guard !headings.isEmpty,
            headings.allSatisfy({ $0.tag.headingLevel != nil }),
            heading.tag != .header
                || heading.children.allSatisfy({ $0.element != nil || $0.text.allSatisfy(\.isWhitespace) }),
            title == nil || heading.text == title
        else { return nil }
        let paragraphs = headings.flatMap {
            paragraphLines($0.children, attributes: attributes($0, from: path), from: path)
        }
        guard !paragraphs.isEmpty else { return nil }
        nodes.remove(at: index)
        return Element(.title, children: paragraphs.map(Node.element))
    }

    // FB2 allows either subsections or prose. Group adjacent prose when both occur.
    private func sectionContent(_ children: [Node], from path: String) -> [Element] {
        func isSection(_ node: Node) -> Bool {
            guard let element = node.element else { return false }
            return element.tag == .section || (element.tag == .aside && !roles(element).isDisjoint(with: ["footnote", "endnote"]))
        }
        guard children.contains(where: isSection) else {
            return blocks(children, from: path)
        }
        var result: [Element] = []
        var prose: [Node] = []
        func flush() {
            var content = blocks(prose, from: path)
            prose.removeAll(keepingCapacity: true)
            guard !content.isEmpty else { return }
            if content.count == 1 && content[0].tag == .image { content.append(Element(.emptyLine)) }
            result.append(Element(.section, children: content.map(Node.element)))
        }
        for node in children {
            guard isSection(node), let section = node.element else {
                prose.append(node)
                continue
            }
            flush()
            var nodes = section.children
            let title = takeTitle(from: &nodes, path: path).map { [Node.element($0)] } ?? []
            var content = sectionContent(nodes, from: path)
            if content.isEmpty || (content.count == 1 && content[0].tag == .image) {
                content.append(Element(.emptyLine))
            }
            result.append(
                Element(
                    .section,
                    attributes: attributes(section, from: path),
                    children: title + content.map(Node.element)
                )
            )
        }
        flush()
        return result
    }

    private func blocks(_ children: [Node], from path: String) -> [Element] {
        var blocks: [Element] = []
        var runs: [Node] = []
        var started = false

        func flush() {
            if runs.contains(where: { $0.element != nil || $0.text.contains(where: { !$0.isWhitespace }) }) {
                blocks.append(contentsOf: paragraphLines(runs, from: path))
            }
            runs.removeAll(keepingCapacity: true)
        }

        for child in children {
            guard let element = child.element else {
                runs.append(child)
                continue
            }
            switch MarkupTag(rawValue: element.localName.lowercased()) {
            case .p, .h1, .h2, .h3, .h4, .h5, .h6, .dt, .figcaption, .address:
                flush()
                let tag: MarkupTag = element.tag.headingLevel != nil ? .subtitle : .p
                blocks += paragraphLines(
                    element.children,
                    tag: tag,
                    attributes: attributes(element, from: path),
                    from: path
                )
            case .div where hasClass("poem", on: element):
                flush()
                blocks += poetry(element, from: path)
            case .div where hasClass("empty-line", on: element):
                flush()
                blocks.append(Element(.emptyLine))
            case .div, .section, .article, .main, .aside, .header, .footer, .figure, .details, .summary,
                .dl, .dd, .nav, .body, .level, .level1, .level2, .level3, .level4, .level5, .level6:
                flush()
                if element.tag == .section { warn(.flattenedSection(document: path, id: element.id)) }
                var nested = self.blocks(element.children, from: path)
                attachAnchor(of: element, to: &nested, from: path)
                blocks += nested
            case .ol, .ul, .menu:
                flush()
                warn(.listConvertedToText(document: path))
                var nested = list(element, from: path)
                attachAnchor(of: element, to: &nested, from: path)
                blocks += nested
            case .table:
                flush()
                blocks += table(element, from: path)
            case .blockquote:
                flush()
                let content = self.blocks(element.children, from: path).map { block -> Element in
                    switch block.tag {
                    case .p, .poem, .subtitle, .table, .emptyLine: block
                    case .image: Element(.p, children: [.element(block)])
                    default: Element(.p, text: block.text)
                    }
                }
                blocks.append(
                    Element(.cite, attributes: attributes(element, from: path), children: content.map(Node.element))
                )
            case .pre:
                flush()
                let attrs = attributes(element, from: path)
                blocks += element.text.components(separatedBy: .newlines).enumerated().map { index, line in
                    Element(.p, attributes: index == 0 ? attrs : [:], children: [.element(.init(.code, text: line))])
                }
            case .hr:
                flush()
                attachAnchor(of: element, to: &blocks, from: path, append: true)
                blocks.append(rule)
            case .img where runs.allSatisfy({ $0.text.allSatisfy(\.isWhitespace) && $0.element == nil }):
                flush()
                let image = convertedImage(element, from: path)
                if let image, started {
                    blocks.append(image)
                } else if let image {
                    blocks.append(Element(.p, children: [.element(image)]))
                } else {
                    warn(.imageReplaced(document: path, source: element.attributes[.src]))
                    blocks.append(Element(.p, text: imageAlt(element), attributes: attributes(element, from: path)))
                }
            default:
                runs.append(child)
            }
            started = !blocks.isEmpty
        }
        flush()
        return blocks
    }

    private func hasClass(_ name: String, on element: Element) -> Bool {
        element.attributes[.class]?.split(whereSeparator: \.isWhitespace).contains(Substring(name)) ?? false
    }

    private func poetry(_ poem: Element, from path: String) -> [Element] {
        let stanzas = poem.elements.filter { hasClass("stanza", on: $0) }.compactMap { stanza -> Element? in
            let verses = stanza.elements.filter { hasClass("verse", on: $0) }.map { verse in
                Element(
                    .v,
                    attributes: attributes(verse, from: path),
                    children: verse.children.flatMap {
                        inline($0, from: path)
                    }
                )
            }
            guard !verses.isEmpty else { return nil }
            return Element(.stanza, children: verses.map(Node.element))
        }
        guard !stanzas.isEmpty else { return blocks(poem.children, from: path) }

        func title(_ item: Element) -> Element {
            let lines = item.elements.map { line in
                Element(.p, children: line.children.flatMap { inline($0, from: path) })
            }
            return Element(.title, children: lines.map(Node.element))
        }

        var children = poem[child: .header].map { [title($0)] } ?? []
        children += stanzas
        children += poem.elements.filter { hasClass(MarkupTag.textAuthor.rawValue, on: $0) }.map { author in
            Element(.textAuthor, children: author.children.flatMap { inline($0, from: path) })
        }
        if let date = poem[child: .time] {
            children.append(Element(.date, text: date.text))
        }
        return [Element(.poem, attributes: attributes(poem, from: path), children: children.map(Node.element))]
    }

    private func paragraphLines(
        _ nodes: [Node],
        tag: MarkupTag = .p,
        attributes: [String: String] = [:],
        from path: String
    ) -> [Element] {
        var lines: [[Node]] = [[]]
        for node in nodes {
            if node.element?.tag == .br { lines.append([]) } else { lines[lines.count - 1].append(node) }
        }
        return lines.enumerated().flatMap { index, line -> [Element] in
            var attrs = index == 0 ? attributes : [:]
            var emitted = Set(attrs[.id].map { [$0] } ?? [])
            let anchors = line.flatMap { $0.element?.descendants() ?? [] }.compactMap { element in
                element.id.flatMap { documentLinks[path]?.anchors[Array($0.utf8)] }
            }.filter { emitted.insert($0).inserted }
            let extra: [String]
            if attrs[.id] == nil, let first = anchors.first {
                attrs[.id] = first
                extra = Array(anchors.dropFirst())
            } else {
                extra = anchors
            }
            let paragraph = Element(tag, attributes: attrs, children: line.flatMap { inline($0, from: path) })
            return extra.map { Element(.p, attributes: [.id: $0]) } + [paragraph]
        }
    }

    private func list(_ list: Element, from path: String) -> [Element] {
        let items = list.elements.filter { $0.tag == .li }
        let reversed = list.attributes[.reversed] != nil
        var number = list.attributes[.start].flatMap(Int.init) ?? (reversed ? items.count : 1)
        var result: [Element] = []
        for item in items {
            number = item.attributes[.value].flatMap(Int.init) ?? number
            let marker = list.tag == .ol ? "\(number). " : "• "
            let next = number.addingReportingOverflow(reversed ? -1 : 1)
            if !next.overflow { number = next.partialValue }
            var itemBlocks = blocks(item.children, from: path)
            if itemBlocks.first?.tag == .p {
                itemBlocks[0].children.insert(.text(marker), at: 0)
            } else {
                itemBlocks.insert(Element(.p, text: marker), at: 0)
            }
            attachAnchor(of: item, to: &itemBlocks, from: path)
            result += itemBlocks
        }
        return result
    }

    private func table(_ table: Element, from path: String) -> [Element] {
        let rows = table.elements.flatMap { child -> [Element] in
            switch child.tag {
            case .tr: [child]
            case .thead, .tbody, .tfoot: child.elements.filter { $0.tag == .tr }
            default: []
            }
        }
        let convertedRows = rows.compactMap { row -> Element? in
            let cells = row.elements.filter { [.th, .td].contains($0.tag) }.map { cell in
                var attributes = attributes(cell, from: path)
                for span in ["rowspan", "colspan"] {
                    if let value = cell.attributes[span], let spanValue = Int(value), spanValue > 0 {
                        attributes[span] = String(spanValue)
                    }
                }
                if let align = cell.attributes[.align], ["left", "right", "center"].contains(align) {
                    attributes[.align] = align
                }
                if let align = cell.attributes[.valign], ["top", "middle", "bottom"].contains(align) {
                    attributes[.valign] = align
                }
                return Element(
                    cell.localName,
                    attributes: attributes,
                    children: cell.children.flatMap { inline($0, from: path) }
                )
            }
            guard !cells.isEmpty else { return nil }
            var attributes: [String: String] = [:]
            if let align = row.attributes[.align], ["left", "right", "center"].contains(align) {
                attributes[.align] = align
            }
            return Element(.tr, attributes: attributes, children: cells.map(Node.element))
        }
        var result: [Element] = []
        if let caption = table[child: .caption] {
            result += paragraphLines(
                caption.children,
                tag: .subtitle,
                attributes: attributes(caption, from: path),
                from: path
            )
        }
        if convertedRows.isEmpty {
            result += paragraphLines(table.children, attributes: attributes(table, from: path), from: path)
        } else {
            result.append(
                Element(.table, attributes: attributes(table, from: path), children: convertedRows.map(Node.element))
            )
        }
        return result
    }

    private func inline(_ node: Node, from path: String, insideLink: Bool = false) -> [Node] {
        guard let element = node.element else {
            if case .text = node { return [node] }
            return []
        }
        let name = MarkupTag(rawValue: element.localName.lowercased())
        if [.script, .style, .source, .track, .head, .template].contains(name) { return [] }
        if name == .br { return [.text(" ")] }
        if name == .img {
            if !insideLink, let image = convertedImage(element, from: path, inline: true) { return [.element(image)] }
            warn(.imageReplaced(document: path, source: element.attributes[.src]))
            return [.text(imageAlt(element))]
        }
        if [.svg, .math, .video, .audio, .object, .iframe].contains(name) {
            warn(.unsupportedElement(document: path, name: name.rawValue))
        }
        if [.svg, .math].contains(name) {
            return [
                .text(
                    element.attributes[.ariaLabel] ?? element[child: .desc]?.text
                        ?? element[child: .title]?.text ?? element.text
                )
            ]
        }
        if [.video, .audio, .object, .iframe].contains(name) {
            let label = element.attributes[.ariaLabel] ?? element.text
            if !label.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return [.text(label)] }
            if name == .video, let poster = element.attributes[.poster],
                let image = convertedImage(Element(.img, attributes: [.src: poster]), from: path, inline: true)
            {
                return [.element(image)]
            }
            if !insideLink, let url = element.attributes[.src] ?? element.attributes[.data],
                let href = href(url, from: path)
            {
                return [
                    .element(
                        Element(.a, text: element.attributes[.title] ?? name.rawValue, attributes: [.xlinkHref: href])
                    )
                ]
            }
            return []
        }
        let children = element.children.flatMap { inline($0, from: path, insideLink: insideLink || name == .a) }
        if name == .a, !insideLink, let url = element.attributes[.href], let href = href(url, from: path) {
            var attributes = [MarkupAttribute.xlinkHref.rawValue: href]
            if roles(element).contains("noteref") { attributes[.type] = "note" }
            return [.element(Element(.a, attributes: attributes, children: children))]
        }
        let styles: [MarkupTag: MarkupTag] = [
            .strong: .strong, .b: .strong, .em: .emphasis, .i: .emphasis,
            .s: .strikethrough, .strike: .strikethrough, .del: .strikethrough, .sub: .sub, .sup: .sup,
            .code: .code, .kbd: .code, .samp: .code, .tt: .code, .var: .emphasis, .dfn: .emphasis,
        ]
        var tags = cssStyles(element.attributes[.style])
        if let native = styles[name], !tags.contains(native) { tags.insert(native, at: 0) }
        let formatted = tags.reversed().reduce(children) { body, tag in
            [.element(Element(tag, children: body))]
        }
        if name == .q { return [.text("“")] + formatted + [.text("”")] }
        if name == .span, let style = element.attributes[.class]?.split(whereSeparator: \.isWhitespace).first {
            return [.element(Element(.style, attributes: [.name: String(style)], children: formatted))]
        }
        if name == .u || name == .ins || name == .mark || declaredUnderline(element.attributes[.style]) {
            return [
                .element(
                    Element(
                        .style,
                        attributes: ["name": name == .mark ? "highlight" : "underline"],
                        children: formatted
                    )
                )
            ]
        }
        if name == .ruby {
            let base = element.children.filter { $0.element?.tag != .rt && $0.element?.tag != .rp }
                .flatMap { inline($0, from: path, insideLink: insideLink) }
            let gloss = element.elements.filter { $0.tag == .rt }.map(\.text).joined(separator: " ")
            return gloss.isEmpty ? base : base + [.text(" (\(gloss))")]
        }
        return formatted
    }

    private func declaredUnderline(_ declarations: String?) -> Bool {
        declarations?.lowercased().split(separator: ";").contains { declaration in
            let pair = declaration.split(separator: ":", maxSplits: 1)
            return pair.count == 2 && pair[0].trimmingCharacters(in: .whitespaces).hasPrefix("text-decoration")
                && pair[1].split(whereSeparator: \.isWhitespace).contains("underline")
        } ?? false
    }

    private func cssStyles(_ declarations: String?) -> [MarkupTag] {
        var properties: [String: String] = [:]
        for declaration in declarations?.lowercased().split(separator: ";") ?? [] {
            let pair = declaration.split(separator: ":", maxSplits: 1)
            if pair.count == 2 {
                properties[pair[0].trimmingCharacters(in: .whitespaces)] =
                    pair[1].trimmingCharacters(in: .whitespaces)
            }
        }
        var tags: [MarkupTag] = []
        if let weight = properties["font-weight"], ["bold", "bolder"].contains(weight) || (Int(weight) ?? 0) >= 600 {
            tags.append(.strong)
        }
        if let italic = properties["font-style"], italic.hasPrefix("italic") || italic.hasPrefix("oblique") {
            tags.append(.emphasis)
        }
        if (properties["text-decoration-line"] ?? properties["text-decoration"])?.contains("line-through") == true {
            tags.append(.strikethrough)
        }
        if let alignment = properties["vertical-align"], ["sub", "super"].contains(alignment) {
            tags.append(alignment == "super" ? .sup : .sub)
        }
        if properties["font-family"]?.contains("monospace") == true { tags.append(.code) }
        return tags
    }

    private func attributes(_ element: Element, from path: String) -> [String: String] {
        var result: [String: String] = [:]
        result[.id] = element.id.flatMap { documentLinks[path]?.anchors[Array($0.utf8)] }
        result[.xmlLang] = element.attributes[.xmlLang] ?? element.attributes[.lang]
        if element.tag == .p || element.tag.headingLevel != nil { result[.style] = element.attributes[.style] }
        return result
    }

    private func attachAnchor(of element: Element, to blocks: inout [Element], from path: String, append: Bool = false)
    {
        let attrs = attributes(element, from: path)
        guard !attrs.isEmpty else { return }
        if !append, !blocks.isEmpty, blocks[0].tag == .p,
            blocks[0].attributes[.id] == nil
        {
            blocks[0].attributes.merge(attrs) { first, _ in first }
        } else {
            blocks.insert(Element(.p, attributes: attrs), at: append ? blocks.endIndex : 0)
        }
    }

    private func href(_ url: String, from path: String) -> String? {
        switch PublicationURL.linkDestination(url, relativeTo: path) {
        case .external: return url
        case .invalid: break
        case let .local(destination, fragment):
            if let target = documentLinks[destination] {
                if let fragment, !fragment.isEmpty {
                    if let id = target.anchors[Array(fragment.utf8)] { return fragmentHref(id) }
                    warn(.unresolvedLink(document: path, href: url))
                }
                return fragmentHref(target.sectionID)
            }
            if let resource = resourcesByPath[destination] { return fragmentHref(resource.binaryID) }
        }
        warn(.unresolvedLink(document: path, href: url))
        return nil
    }

    private func convertedImage(_ image: Element, from path: String, inline: Bool = false) -> Element? {
        guard let url = image.attributes[.src],
            case let .local(destination, _) = PublicationURL.linkDestination(url, relativeTo: path),
            let asset = resourcesByPath[destination], Self.supportsImage(asset.mediaType)
        else { return nil }
        var attributes = inline ? [:] : attributes(image, from: path)
        attributes[.xlinkHref] = fragmentHref(asset.binaryID)
        attributes[.alt] = image.attributes[.alt]
        if !inline { attributes[.title] = image.attributes[.title] }
        return Element(.image, attributes: attributes)
    }

    private func imageAlt(_ image: Element) -> String {
        image.attributes[.alt] ?? image.attributes[.ariaLabel] ?? image.attributes[.title] ?? ""
    }

    private func containsNotes(_ body: Element) -> Bool {
        body.descendants().contains { element in
            !roles(element).isDisjoint(with: ["endnotes", "endnote", "footnotes", "footnote", "rearnotes", "rearnote"])
        }
    }

    private func roles(_ element: Element) -> Set<String> {
        let types =
            element.attributes[.epubType] ?? element.linkedAttribute("type", namespace: XMLNamespace.epub) ?? ""
        let roles = element.attributes[.role]?.split(whereSeparator: \.isWhitespace) ?? []
        return Set(
            types.split(whereSeparator: \.isWhitespace).map(String.init)
                + roles.filter { $0.hasPrefix("doc-") }.map { String($0.dropFirst(4)) }
        )
    }

    private static func validID(_ value: String, fallback: String) -> String {
        PublicationXML.isNCName(value) ? value : fallback
    }

    private static func supportsImage(_ mediaType: EBOOK.MediaType) -> Bool {
        [.png, .jpeg, .gif].contains(mediaType)
    }
}
