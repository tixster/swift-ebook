import EBOOKCore

#if canImport(FoundationEssentials)
    import FoundationEssentials
#else
    import Foundation
#endif

enum EPUBNavigationEditor {
    enum Change {
        case add(id: String, path: String, title: String, before: String?)
        case rename(path: String, title: String)
        case remove(path: String)
    }

    private typealias Element = PublicationXML.Element
    private static let xhtml = XMLNamespace.xhtml
    private static let ncx = XMLNamespace.ncx

    static func apply(
        _ changes: [Change],
        to root: PublicationXML.Element,
        path: String,
        version: EPUB.Version,
        identifier: String?
    ) throws {
        switch version {
        case .epub2: try editNCX(changes, in: root, path: path, identifier: identifier)
        case .epub3: try editXHTML(changes, in: root, path: path)
        }
    }

    private static func editXHTML(_ changes: [Change], in root: Element, path: String) throws {
        guard let body = root.first(.body, in: xhtml),
            let contents = EPUBNavigationReader.findContents(in: body),
            let list = contents.first(.ol, in: xhtml)
        else { throw EPUB.Failure.invalidNavigationDocument }
        let base: String
        if let href = XHTMLTextMarkup.baseHref(in: root) {
            guard
                case let .local(location, _) = EPUBArchive.linkDestination(href, relativeTo: path, allowDirectory: true)
            else { throw EPUB.Failure.invalidNavigationDocument }
            base = location
        } else {
            base = path
        }

        func destination(_ node: Element) -> (path: String, fragment: String?)? {
            target(node.first(.a, in: xhtml)?.attributes[.href], base: base)
        }

        func remove(_ path: String, from list: Element) throws {
            for item in list.all(.li, in: xhtml) {
                let nested = item.first(.ol, in: xhtml)
                if let nested { try remove(path, from: nested) }
                if destination(item)?.path == path {
                    // A parent can point to the deleted document while its children point elsewhere.
                    for child in nested?.all(.li, in: xhtml) ?? [] { try list.insertChild(child, before: item) }
                    try list.removeChild(item)
                } else if let nested, nested.all(.li, in: xhtml).isEmpty {
                    try item.removeChild(nested)
                }
            }
        }

        for change in changes {
            switch change {
            case let .add(_, path, title, next):
                let href = PublicationXML.escape(relativeHref(path, from: base), attribute: true)
                let node = try element(
                    "<li xmlns=\"\(xhtml)\"><a href=\"\(href)\">\(PublicationXML.escape(title))</a></li>"
                )
                let before = next.flatMap { next in list.all(.li, in: xhtml).first { destination($0)?.path == next } }
                try list.insertChild(node, before: before)
            case let .rename(path, title):
                for item in descendants(in: list) where item.matches(.li, in: xhtml) {
                    guard let destination = destination(item), destination.path == path, destination.fragment == nil,
                        let label = item.first(.a, in: xhtml)
                    else { continue }
                    try rename(label, to: title, in: item, namespace: xhtml)
                }
            case let .remove(path):
                for navigation in descendants(in: body) where navigation.matches(.nav, in: xhtml) {
                    guard let section = navigation.first(.ol, in: xhtml) else { continue }
                    try remove(path, from: section)
                    if navigation != contents, section.all(.li, in: xhtml).isEmpty {
                        try root.path(to: { $0 == navigation })?.dropLast().last?.removeChild(navigation)
                    }
                }
            }
        }
        guard !list.all(.li, in: xhtml).isEmpty else { throw EPUB.Failure.invalidNavigationDocument }
    }

    private static func editNCX(_ changes: [Change], in root: Element, path: String, identifier: String?) throws {
        guard let map = root.first("navMap", in: ncx) else { throw EPUB.Failure.invalidNavigationDocument }
        let head = root.first(.head, in: ncx)
        if let identifier {
            guard let head else { throw EPUB.Failure.invalidNavigationDocument }
            if let uid = head.all(.meta, in: ncx).first(where: { $0.attributes[.name] == "dtb:uid" }) {
                try uid.setAttribute("content", to: identifier)
            } else {
                let attributes = ["xmlns": ncx, "name": "dtb:uid", "content": identifier]
                try head.insertChild(element(RichTextXML.element(.meta, attributes: attributes, content: nil)))
            }
        }
        func destination(_ node: Element) -> (path: String, fragment: String?)? {
            target(node.first("content", in: ncx)?.attributes[.src], base: path)
        }

        func removePoints(_ path: String, from parent: Element) throws {
            for point in parent.all("navPoint", in: ncx) {
                try removePoints(path, from: point)
                if destination(point)?.path == path {
                    for child in point.all("navPoint", in: ncx) { try parent.insertChild(child, before: point) }
                    try parent.removeChild(point)
                }
            }
        }

        let numbered = descendants(in: root).contains { $0.attributes[.playOrder] != nil }
        for change in changes {
            switch change {
            case let .add(id, documentPath, title, next):
                var ids = Set(descendants(in: root).compactMap { $0.attributes[.id] })
                let pointID = EPUBMetadataMarkup.allocate("point-\(id)", in: &ids)
                let href = PublicationXML.escape(relativeHref(documentPath, from: path), attribute: true)
                let idAttribute = PublicationXML.escape(pointID, attribute: true)
                let point = try element(
                    """
                    <navPoint xmlns="\(ncx)" id="\(idAttribute)"><navLabel><text>\(PublicationXML.escape(title))</text></navLabel><content src="\(href)"/></navPoint>
                    """
                )
                let before = next.flatMap { next in map.all("navPoint", in: ncx).first { destination($0)?.path == next }
                }
                try map.insertChild(point, before: before)
            case let .rename(document, title):
                for point in descendants(in: map) where point.matches("navPoint", in: ncx) {
                    guard let destination = destination(point), destination.path == document,
                        destination.fragment == nil,
                        let label = point.first("navLabel", in: ncx), let text = label.first("text", in: ncx)
                    else { continue }
                    try rename(text, to: title, in: label, namespace: ncx)
                }
            case let .remove(path):
                try removePoints(path, from: map)
                for (group, name) in [("pageList", "pageTarget"), ("navList", "navTarget")] {
                    for parent in root.all(group, in: ncx) {
                        for item in parent.all(name, in: ncx) where destination(item)?.path == path {
                            try parent.removeChild(item)
                        }
                        if parent.all(name, in: ncx).isEmpty { try root.removeChild(parent) }
                    }
                }
            }
        }
        guard !map.all("navPoint", in: ncx).isEmpty else { throw EPUB.Failure.invalidNavigationDocument }
        let structureChanged = changes.contains {
            switch $0 {
            case .add, .remove: true
            case .rename: false
            }
        }
        guard structureChanged else { return }
        if numbered {
            var orders: [String: Int] = [:]
            for node in descendants(in: root) where ["navPoint", "pageTarget", "navTarget"].contains(node.localName) {
                guard node.namespace == ncx, let source = node.first("content", in: ncx)?.attributes[.src] else {
                    continue
                }
                let key =
                    destination(node).map { destination in
                        EPUBArchive.href(for: destination.path) + (destination.fragment.map(fragmentHref) ?? "")
                    } ?? source
                let order = orders[key] ?? orders.count + 1
                orders[key] = order
                try node.setAttribute("playOrder", to: String(order))
            }
        }
        func depth(of element: Element) -> Int {
            let children = element.all("navPoint", in: ncx)
            return (children.map { depth(of: $0) + 1 }.max() ?? 0)
        }
        let pages = root.all("pageList", in: ncx).flatMap { $0.all("pageTarget", in: ncx) }
        var maxPage = "0"
        for page in pages {
            guard let value = page.attributes[.value], let number = EPUBPageListMarkup.positiveInteger(value) else {
                continue
            }
            if number.count > maxPage.count || (number.count == maxPage.count && number > maxPage) {
                maxPage = number
            }
        }
        for (name, value) in [
            ("dtb:depth", String(depth(of: map))), ("dtb:totalPageCount", String(pages.count)),
            ("dtb:maxPageNumber", maxPage),
        ] {
            try head?.all(.meta, in: ncx).first { $0.attributes[.name] == name }?.setAttribute(
                "content",
                to: value
            )
        }
    }

    private static func relativeHref(_ path: String, from base: String) -> String {
        EPUBArchive.href(for: path, relativeTo: base.hasSuffix("/") ? base + "_" : base)
    }

    private static func target(_ href: String?, base: String) -> (String, String?)? {
        guard let href, case let .local(path, fragment) = EPUBArchive.linkDestination(href, relativeTo: base)
        else { return nil }
        return (path, fragment)
    }

    private static func rename(_ element: Element, to title: String, in parent: Element, namespace: String) throws {
        if element.replaceText(with: title) { return }
        var attributes = element.attributes
        if let prefix = element.qualifiedName.split(separator: ":", maxSplits: 1).dropLast().first {
            attributes["xmlns:" + prefix] = namespace
        } else {
            attributes[.xmlns] = namespace
        }
        for key in element.attributes.keys {
            let parts = key.split(separator: ":", maxSplits: 1)
            if parts.count == 2, parts[0] != "xml", parts[0] != "xmlns",
                let namespace = element.namespaceURI(forPrefix: String(parts[0]))
            {
                attributes["xmlns:" + parts[0]] = namespace
            }
        }
        let markup = try RichTextXML.element(
            element.qualifiedName,
            attributes: attributes,
            content: PublicationXML.escape(title)
        )
        try parent.replaceChild(element, with: try self.element(markup))
    }

    private static func descendants(in element: Element) -> [Element] {
        element.elements.flatMap { [$0] + descendants(in: $0) }
    }

    private static func element(_ markup: String) throws -> Element {
        try PublicationXML(data: Data(markup.utf8)).root
    }
}
