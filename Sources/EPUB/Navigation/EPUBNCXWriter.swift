import EBOOKCore

#if canImport(FoundationEssentials)
    import FoundationEssentials
#else
    import Foundation
#endif

enum EPUBNCXWriter {
    static func make(
        from root: PublicationXML.Element,
        navigationPath: String,
        path: String,
        title: String,
        language: String,
        identifier: String
    ) throws -> Data? {
        let items = try EPUBNavigationReader.tableOfContents(in: root, version: .epub3)
        var base = navigationPath
        if let href = XHTMLTextMarkup.baseHref(in: root) {
            guard
                case let .local(location, _) = EPUBArchive.linkDestination(
                    href,
                    relativeTo: navigationPath,
                    allowDirectory: true
                )
            else { return nil }
            base = location
        }

        var pointCount = 0
        var orders: [String: Int] = [:]
        func points(
            _ items: [EPUB.NavigationItem],
            depth: Int
        ) -> (markup: String, depth: Int) {
            var markup = ""
            var maximumDepth = 0
            for item in items {
                guard let href = item.href, !href.isEmpty,
                    case let .local(destination, fragment) = EPUBArchive.linkDestination(href, relativeTo: base)
                else {
                    // NCX needs a destination on every point. Promote children of headings without a link.
                    let children = points(item.children, depth: depth)
                    markup += children.markup
                    maximumDepth = max(maximumDepth, children.depth)
                    continue
                }
                let src = EPUBArchive.href(for: destination, relativeTo: path) + (fragment.map(fragmentHref) ?? "")
                let order = orders[src] ?? orders.count + 1
                orders[src] = order
                pointCount += 1
                let id = pointCount
                let children = points(item.children, depth: depth + 1)
                let label = PublicationXML.escape(item.title)
                markup += """
                    <navPoint id="point-\(id)" playOrder="\(order)"><navLabel><text>\(label)</text></navLabel>
                    <content src="\(PublicationXML.escape(src, attribute: true))"/>\(children.markup)</navPoint>
                    """
                maximumDepth = max(maximumDepth, depth, children.depth)
            }
            return (markup, maximumDepth)
        }

        let contents = points(items, depth: 1)
        guard !contents.markup.isEmpty else { return nil }
        let lang = PublicationXML.escape(language, attribute: true)
        let uid = PublicationXML.escape(identifier, attribute: true)
        let ncx = """
            <?xml version="1.0" encoding="UTF-8"?>
            <ncx xmlns="\(XMLNamespace.ncx)" version="2005-1" xml:lang="\(lang)">
            <head><meta name="dtb:uid" content="\(uid)"/><meta name="dtb:depth" content="\(contents.depth)"/>
            <meta name="dtb:totalPageCount" content="0"/><meta name="dtb:maxPageNumber" content="0"/></head>
            <docTitle><text>\(PublicationXML.escape(title))</text></docTitle><navMap>\(contents.markup)</navMap>
            </ncx>
            """
        return try PublicationXML.encode(ncx)
    }
}
