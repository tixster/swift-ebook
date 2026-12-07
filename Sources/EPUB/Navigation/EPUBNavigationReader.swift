import EBOOKCore

enum EPUBNavigationReader {
    private static let xhtml = XMLNamespace.xhtml
    private static let epub = XMLNamespace.epub
    private static let ncx = XMLNamespace.ncx

    static func tableOfContents(
        in root: PublicationXML.Element,
        version: EPUB.Version,
        resolveTarget: (String) -> EPUB.NavigationTarget? = { _ in nil }
    ) throws -> [EPUB.NavigationItem] {
        switch version {
        case .epub2:
            guard root.matches("ncx", in: ncx), let map = root.first("navMap", in: ncx) else {
                throw EPUB.Failure.invalidNavigationDocument
            }
            let items = try ncxItems(in: map, resolveTarget: resolveTarget)
            guard !items.isEmpty else { throw EPUB.Failure.invalidNavigationDocument }
            return items
        case .epub3:
            guard let body = root.first("body", in: xhtml),
                let navigation = findContents(in: body),
                let list = navigation.first("ol", in: xhtml)
            else { throw EPUB.Failure.invalidNavigationDocument }
            return navigationItems(in: list, resolveTarget: resolveTarget)
        }
    }

    private static func ncxItems(
        in parent: PublicationXML.Element,
        resolveTarget: (String) -> EPUB.NavigationTarget?
    ) throws -> [EPUB.NavigationItem] {
        try parent.all("navPoint", in: ncx).map { point in
            let labels = point.all("navLabel", in: ncx)
            guard let label = labels.lazy.compactMap({ $0.first("text", in: ncx) }).first,
                let href = point.first("content", in: ncx)?.attributes["src"], !href.isEmpty
            else {
                throw EPUB.Failure.invalidNavigationDocument
            }
            return EPUB.NavigationItem(
                title: tokens(label.text).joined(separator: " "),
                href: href,
                target: resolveTarget(href),
                children: try ncxItems(in: point, resolveTarget: resolveTarget)
            )
        }
    }

    static func findContents(in element: PublicationXML.Element) -> PublicationXML.Element? {
        if element.matches("nav", in: xhtml),
            tokens(element.attribute("type", in: epub)).contains(EPUBNavigationType.contents)
        {
            return element
        }
        return element.elements.lazy.compactMap { findContents(in: $0) }.first
    }

    private static func navigationItems(
        in list: PublicationXML.Element,
        resolveTarget: (String) -> EPUB.NavigationTarget?
    ) -> [EPUB.NavigationItem] {
        list.all("li", in: xhtml).compactMap { item in
            guard let label = item.first("a", in: xhtml) ?? item.first("span", in: xhtml) else { return nil }
            let href = label.matches("a", in: xhtml) ? label.attributes["href"] : nil
            let children = item.first("ol", in: xhtml).map { navigationItems(in: $0, resolveTarget: resolveTarget) }
            return EPUB.NavigationItem(
                title: EPUBPageListMarkup.navigationLabel(label),
                href: href,
                target: href.flatMap(resolveTarget),
                children: children ?? []
            )
        }
    }

    private static func tokens(_ text: String?) -> [String] {
        text?.split(whereSeparator: \.isWhitespace).map(String.init) ?? []
    }
}
