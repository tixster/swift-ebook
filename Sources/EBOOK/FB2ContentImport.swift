import EBOOKCore

/// Normalizes native FB2 chapter fragments into the common XHTML document tree.
struct FB2ContentImport {
    typealias Element = EBOOK.Element
    typealias Node = EBOOK.Node
    private let nativeIDs: [[UInt8]: String]
    private let resources: [[UInt8]: String]
    private let stylesheets: [String]

    init(chapters: [EBOOK.Document], resources assets: [EBOOK.Resource]) {
        var nativeIDs: [[UInt8]: String] = [:]
        for document in chapters {
            for id in document.root.descendants().compactMap(\.id) {
                nativeIDs[Array(id.utf8)] = document.path
            }
        }
        var resources: [[UInt8]: String] = [:]
        var stylesheets: [String] = []
        for resource in assets {
            guard case let .file(path, _) = resource.source else { continue }
            resources[Array(resource.id.utf8)] = path
            if resource.mediaType == .css {
                stylesheets.append(path)
            }
        }
        self.nativeIDs = nativeIDs
        self.resources = resources
        self.stylesheets = stylesheets
    }

    func navigation(for document: EBOOK.Document) -> EBOOK.NavigationItem {
        let path = PublicationURL.href(for: document.path)
        func items(in section: Element) -> [EBOOK.NavigationItem] {
            section.elements.filter { $0.localName == "section" }.flatMap { child in
                let children = items(in: child)
                guard let title = child[child: "title"]?.text, title.contains(where: { !$0.isWhitespace }),
                    let id = child.id
                else { return children }
                return [EBOOK.NavigationItem(title: title, target: path + fragmentHref(id), children: children)]
            }
        }
        let children = document.root[child: "section"].map(items(in:)) ?? []
        return .init(title: document.title, target: path, children: children)
    }

    func root(for document: EBOOK.Document, language: String) -> Element {
        let source = document.root
        let lang = source.attributes["xml:lang"] ?? language
        let head = Element(
            "head",
            children: [.element(Element("title", text: document.title))]
                + stylesheets.map { path in
                    .element(
                        Element(
                            "link",
                            attributes: [
                                "rel": "stylesheet", "type": MediaType.css,
                                "href": PublicationURL.href(for: path, relativeTo: document.path),
                            ]
                        )
                    )
                }
        )
        var bodyAttributes: [String: String] = [:]
        if source.attributes["name"] == "notes" { bodyAttributes["epub:type"] = "footnotes" }
        if source.attributes["name"] == "comments" { bodyAttributes["epub:type"] = "endnotes" }
        let children = source.children.flatMap { node -> [Node] in
            guard let element = node.element else { return [node] }
            let projected = project(
                element,
                path: document.path,
                level: 1,
                parent: "body",
                namespaces: source.attributes
            )
            if element.localName == "section" {
                for (name, value) in projected.attributes { bodyAttributes[name] = value }
                return projected.children
            }
            return [.element(projected)]
        }
        let body = Element("body", attributes: bodyAttributes, children: children)
        return Element(
            "html",
            attributes: [
                "xmlns": XMLNamespace.xhtml, "xmlns:epub": XMLNamespace.epub, "xml:lang": lang, "lang": lang,
            ],
            children: [.element(head), .element(body)]
        )
    }

    private func project(
        _ source: Element,
        path: String,
        level: Int,
        parent: String,
        namespaces: [String: String]
    ) -> Element {
        let scope = namespaces.merging(source.attributes.filter { $0.key.hasPrefix("xmlns") }) { _, local in local }
        var attributes = source.attributes.filter { key, _ in
            ["id", "xml:id", "xml:lang", "alt", "title", "colspan", "rowspan"].contains(key)
        }
        var name = source.localName
        let nextLevel = name == "section" && parent != "body" ? level + 1 : level
        let children: [Node]
        switch name {
        case "section", "p", "strong", "sub", "sup", "code", "table", "tr", "td", "th":
            if ["tr", "th", "td"].contains(name) {
                if let align = source.attributes["align"] {
                    attributes["style", default: ""] += "text-align: \(align);"
                }
                if let align = source.attributes["valign"] {
                    attributes["style", default: ""] += "vertical-align: \(align);"
                }
            }
        case "title":
            let headings = source.elements.map { child -> Node in
                if child.localName == "empty-line" { return .element(Element("br")) }
                let body = child.children.map { node in
                    node.element.map {
                        .element(project($0, path: path, level: level, parent: "title", namespaces: scope))
                    } ?? node
                }
                return .element(
                    Element(
                        "h\(min(level, 6))",
                        attributes: child.attributes.filter {
                            ["id", "xml:id", "xml:lang"].contains($0.key)
                        },
                        children: body
                    )
                )
            }
            return Element("header", attributes: attributes, children: headings)
        case "subtitle": name = "h\(min(level + 1, 6))"
        case "style":
            switch source.attributes["name"] {
            case "underline": name = "u"
            case "highlight": name = "mark"
            default:
                name = "span"
                attributes["class"] = source.attributes["name"]
            }
        case "strikethrough": name = "s"
        case "emphasis": name = "em"
        case "empty-line":
            return Element("div", attributes: ["class": "empty-line"], children: [.element(Element("br"))])
        case "poem", "stanza", "annotation":
            attributes["class"] = name
            name = "div"
        case "v":
            attributes["class"] = "verse"
            name = "div"
        case "text-author":
            name = "p"
            attributes["class"] = "text-author"
        case "epigraph", "cite":
            if name == "epigraph" { attributes["epub:type"] = "epigraph" }
            name = "blockquote"
        case "date":
            name = "time"
            attributes["datetime"] = source.attributes["value"]
        case "image":
            let href = source.linkedAttribute("href", inherited: scope)
            let alt = attributes["alt"] ?? attributes["title"] ?? ""
            if let href, let id = EBOOK.fragmentID(href), let asset = resources[Array(id.utf8)] {
                attributes["src"] = PublicationURL.href(for: asset, relativeTo: path)
            } else if let href, case .external = PublicationURL.linkDestination(href, relativeTo: path) {
                attributes["src"] = href
            } else {
                return Element("span", text: alt, attributes: attributes.filter { $0.key != "alt" })
            }
            attributes["alt"] = alt
            return Element("img", attributes: attributes)
        case "a":
            if let url = source.linkedAttribute("href", inherited: scope) {
                if let id = EBOOK.fragmentID(url) {
                    if let destination = nativeIDs[Array(id.utf8)] {
                        attributes["href"] =
                            (destination == path ? "" : PublicationURL.href(for: destination, relativeTo: path))
                            + fragmentHref(id)
                    } else if let file = resources[Array(id.utf8)] {
                        attributes["href"] = PublicationURL.href(for: file, relativeTo: path)
                    }
                } else {
                    attributes["href"] = url
                }
            }
            if attributes["href"] == nil {
                name = "span"
            } else if source.attributes["type"] == "note" {
                attributes["epub:type"] = "noteref"
            }
        default:
            attributes["class"] = name
            name = "span"
        }
        children = source.children.map { child in
            child.element.map {
                .element(project($0, path: path, level: nextLevel, parent: source.localName, namespaces: scope))
            } ?? child
        }
        return Element(name, attributes: attributes, children: children)
    }
}
