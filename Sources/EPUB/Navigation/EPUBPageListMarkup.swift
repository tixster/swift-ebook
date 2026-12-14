import EBOOKCore

enum EPUBPageListMarkup {
    typealias Element = PublicationXML.Element
    typealias PageList = EPUB.PageList
    typealias Page = EPUB.PageReference
    typealias Diagnostic = EPUB.Diagnostic
    static let ncx = XMLNamespace.ncx
    private static let xhtml = XHTMLTextMarkup.namespace
    private static let epub = XMLNamespace.epub

    static func read(
        _ root: Element,
        version: EPUB.Version,
        path: String
    ) -> (list: PageList?, diagnostics: [Diagnostic]) {
        var diagnostics: [Diagnostic] = []
        func report(_ code: Diagnostic.Code, _ location: String) {
            diagnostics.append(Diagnostic(code: code, context: "\(path)/\(location)"))
        }
        let lists: [Element]
        switch version {
        case .epub2:
            lists = root.all("pageList", in: ncx)
        case .epub3:
            var found: [Element] = []
            func find(_ element: Element) {
                if element.matches(.nav, in: xhtml),
                    element.attribute(.type, in: epub)?.split(whereSeparator: \.isWhitespace)
                        .contains(where: { $0 == EPUBNavigationType.pages })
                        == true
                {
                    found.append(element)
                }
                for child in element.elements { find(child) }
            }
            if let body = root.first(.body, in: xhtml) { find(body) }
            lists = found
        }
        guard let first = lists.first else { return (nil, []) }
        if lists.count > 1 { report(.invalidPageList, EPUBNavigationType.pages) }

        let title: String?
        var pages: [Page] = []
        switch version {
        case .epub2:
            title = ncxLabel(first)
            var numbers: [Page.NCX.Kind: Set<String>] = [:]
            var ids: Set<String> = []
            func reserveIDs(_ element: Element) {
                if element.matches("pageTarget", in: ncx) { return }
                if let id = element.attributes[.id] { ids.insert(id) }
                for child in element.elements { reserveIDs(child) }
            }
            reserveIDs(root)
            for (index, target) in first.all("pageTarget", in: ncx).enumerated() {
                let location = "pageList/pageTarget[\(index + 1)]"
                let contents = target.all("content", in: ncx)
                guard let label = ncxLabel(target), contents.count == 1,
                    let href = contents.first?.attributes[.src], !normalized(href).isEmpty,
                    let type = target.attributes[.type].flatMap(Page.NCX.Kind.init(rawValue:)),
                    let id = target.attributes[.id], PublicationXML.isNCName(id), ids.insert(id).inserted
                else {
                    report(.invalidPageReference, location)
                    continue
                }
                let value = target.attributes[.value]
                if let value {
                    guard let number = positiveInteger(value), numbers[type, default: []].insert(number).inserted else {
                        report(.invalidPageReference, location + "/@value")
                        continue
                    }
                }
                pages.append(Page(label: label, href: href, ncx: .init(kind: type, value: value, id: id)))
            }
        case .epub3:
            let orderedLists = first.all(.ol, in: xhtml)
            let heading = first.elements.first {
                $0.namespace == xhtml && ["h1", "h2", "h3", "h4", "h5", "h6"].contains($0.localName)
            }
            title = heading.map { normalized($0.text) }
            if orderedLists.count != 1 { report(.invalidPageList, "nav/page-list/ol") }
            func readItems(_ list: Element, location: String) {
                let items = list.all(.li, in: xhtml)
                if items.isEmpty { report(.invalidPageList, location) }
                for (index, item) in items.enumerated() {
                    let itemPath = "\(location)/li[\(index + 1)]"
                    let links = item.all(.a, in: xhtml)
                    let nested = item.all(.ol, in: xhtml)
                    if let link = links.first {
                        let text = navigationLabel(link)
                        if let href = link.attributes[.href], !normalized(href).isEmpty, !text.isEmpty,
                            links.count == 1
                        {
                            pages.append(Page(label: text, href: href))
                        } else {
                            report(.invalidPageReference, itemPath)
                        }
                    } else if nested.isEmpty || item.first(.span, in: xhtml) == nil {
                        report(.invalidPageReference, itemPath)
                    }
                    if nested.count > 1 { report(.invalidPageList, itemPath) }
                    for child in nested { readItems(child, location: itemPath + "/ol") }
                }
            }
            if let list = orderedLists.first { readItems(list, location: "nav/page-list/ol") }
        }
        if pages.isEmpty && diagnostics.isEmpty { report(.invalidPageList, EPUBNavigationType.pages) }
        return (PageList(title: title, pages: pages), diagnostics)
    }

    static func write(
        _ list: PageList?,
        version: EPUB.Version
    ) throws -> (markup: String, count: Int, maxNumber: String) {
        guard let list else { return ("", 0, "0") }
        guard !list.pages.isEmpty else { throw EPUB.CreationError.invalidNavigation(EPUBNavigationType.pages) }
        let title = list.title.map { PublicationXML.escape($0) }
        var maximum = "0"
        var identifiers = Set(list.pages.compactMap { $0.ncx?.id })
        var numbers: [Page.NCX.Kind: Set<String>] = [:]
        let entries = try list.pages.enumerated().map { index, page in
            guard !normalized(page.label).isEmpty, !normalized(page.href).isEmpty else {
                throw EPUB.CreationError.invalidNavigation("page-list/\(index + 1)")
            }
            let label = PublicationXML.escape(page.label)
            if version == .epub3 {
                return "<li>" + (try RichTextXML.element(.a, attributes: [MarkupAttribute.href.rawValue: page.href], content: label))
                    + "</li>"
            }

            let number = positiveInteger(normalized(page.label))
            let metadata = page.ncx ?? Page.NCX(kind: number == nil ? .special : .normal, value: number)
            var generated = "page-\(index + 1)"
            if metadata.id == nil {
                while !identifiers.insert(generated).inserted { generated.append("-") }
            }
            var attributes = [MarkupAttribute.id.rawValue: metadata.id ?? generated, "type": metadata.kind.rawValue]
            if let value = metadata.value {
                guard let canonical = positiveInteger(value),
                    numbers[metadata.kind, default: []].insert(canonical).inserted
                else {
                    throw EPUB.CreationError.invalidNavigation("page-list/\(index + 1)/@value")
                }
                if canonical.count > maximum.count || (canonical.count == maximum.count && canonical > maximum) {
                    maximum = canonical
                }
                attributes[.value] = value
            }
            let link = try RichTextXML.element("content", attributes: [MarkupAttribute.src.rawValue: page.href], content: nil)
            return try RichTextXML.element(
                "pageTarget",
                attributes: attributes,
                content: "<navLabel><text>\(label)</text></navLabel>" + link
            )
        }.joined()
        if version == .epub2 {
            let heading = title.map { "<navLabel><text>\($0)</text></navLabel>" } ?? ""
            return ("<pageList>\(heading)\(entries)</pageList>", list.pages.count, maximum)
        }
        let heading = title.map { "<h2>\($0)</h2>" } ?? ""
        return (
            "<nav epub:type=\"\(EPUBNavigationType.pages)\">\(heading)<ol>\(entries)</ol></nav>", list.pages.count,
            maximum
        )
    }

    private static func ncxLabel(_ element: Element) -> String? {
        element.all("navLabel", in: ncx).lazy.compactMap {
            $0.first("text", in: ncx).map { normalized($0.text) }
        }.first { !$0.isEmpty }
    }

    private static func normalized(_ text: String) -> String {
        text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    static func positiveInteger(_ value: String) -> String? {
        let value = normalized(value)
        guard !value.isEmpty, value.utf8.allSatisfy({ (48...57).contains($0) }) else { return nil }
        let significant = value.drop(while: { $0 == "0" })
        return significant.isEmpty ? nil : String(significant)
    }

    static func navigationLabel(_ link: Element) -> String {
        func text(_ node: PublicationXML.Node) -> String {
            switch node {
            case let .text(value): return value
            case let .element(element):
                if element.matches(.img, in: xhtml) {
                    return element.attributes[.alt] ?? element.attributes[.title] ?? ""
                }
                if element.localName == "svg" { return element.first(.title, in: element.namespace ?? "")?.text ?? "" }
                return element.children.map(text).joined()
            case .comment, .processingInstruction: return ""
            }
        }
        let label = normalized(link.children.map(text).joined())
        return label.isEmpty ? normalized(link.attributes[.title] ?? "") : label
    }
}
