import EBOOKCore

enum EPUBLandmarkMarkup {
    typealias Element = PublicationXML.Element
    typealias Landmark = EPUB.Landmark
    typealias Landmarks = EPUB.Landmarks
    typealias Diagnostic = EPUB.Diagnostic
    private static let xhtml = XHTMLTextMarkup.namespace
    private static let epub = XMLNamespace.epub

    static func read(_ root: Element, path: String) -> (Landmarks?, [Diagnostic]) {
        var sections: [Element] = []
        func find(_ element: Element) {
            if element.matches(.nav, in: xhtml),
                tokens(element.attribute(.type, in: epub)).contains(EPUBNavigationType.landmarks)
            {
                sections.append(element)
            }
            for child in element.elements { find(child) }
        }
        if let body = root.first(.body, in: xhtml) { find(body) }
        guard let first = sections.first else { return (nil, []) }
        var issues: [Diagnostic] = []
        let lists = first.all(.ol, in: xhtml)
        if sections.count != 1 || lists.count != 1 {
            issues.append(.init(code: .invalidLandmarks, context: "\(path)/nav[landmarks]"))
        }
        func entries(_ list: Element, location: String) -> [Landmark] {
            let items = list.all(.li, in: xhtml)
            if items.isEmpty || items.count != list.elements.count {
                issues.append(.init(code: .invalidLandmarks, context: location))
            }
            return items.enumerated().compactMap { index, item in
                let itemPath = "\(location)/li[\(index + 1)]"
                let labels = item.elements.filter { $0.matches(.a, in: xhtml) || $0.matches(.span, in: xhtml) }
                let sublists = item.all(.ol, in: xhtml)
                let children = sublists.first.map { entries($0, location: itemPath + "/ol") } ?? []
                guard let label = labels.first else {
                    issues.append(.init(code: .invalidLandmark, context: itemPath))
                    return nil
                }
                let href = label.attributes[.href]
                let linked = label.localName == "a"
                let roles = tokens(label.attribute(.type, in: epub)).map(Landmark.Role.init(rawValue:))
                let entry = Landmark(
                    label: EPUBPageListMarkup.navigationLabel(label),
                    href: linked ? href : nil,
                    roles: linked ? roles : [],
                    children: children
                )
                guard labels.count == 1, sublists.count <= 1,
                    item.elements.elementsEqual(labels + sublists, by: { $0 === $1 }),
                    !linked || href != nil, valid(entry)
                else {
                    issues.append(.init(code: .invalidLandmark, context: itemPath))
                    return nil
                }
                return entry
            }
        }
        let title = first.elements.first {
            $0.namespace == xhtml && ["h1", "h2", "h3", "h4", "h5", "h6"].contains($0.localName)
        }.map(EPUBPageListMarkup.navigationLabel)
        let landmarks = lists.first.map { entries($0, location: "\(path)/nav[landmarks]/ol") } ?? []
        return (
            .init(
                title: title,
                entries: landmarks,
                isHidden: first.attributes[.hidden] != nil,
                prefixes: root.attribute(.prefix, in: epub)
            ), issues
        )
    }

    static func write(_ landmarks: Landmarks) throws -> String {
        guard !landmarks.entries.isEmpty else {
            throw EPUB.CreationError.invalidNavigation(EPUBNavigationType.landmarks)
        }
        func list(_ entries: [Landmark]) throws -> String {
            let items = try entries.map { entry in
                guard valid(entry) else { throw EPUB.CreationError.invalidNavigation("landmarks/\(entry.label)") }
                let label = PublicationXML.escape(entry.label)
                let content =
                    try entry.href.map {
                        try RichTextXML.element(
                            .a,
                            attributes: [MarkupAttribute.href.rawValue: $0, MarkupAttribute.epubType.rawValue: entry.roles.map(\.rawValue).joined(separator: " ")],
                            content: label
                        )
                    } ?? "<span>\(label)</span>"
                let nested = try entry.children.isEmpty ? "" : list(entry.children)
                return "<li>\(content)\(nested)</li>"
            }.joined()
            return "<ol>\(items)</ol>"
        }
        let header = landmarks.title.map { "<h2>\(PublicationXML.escape($0))</h2>" } ?? ""
        var attributes = [MarkupAttribute.epubType.rawValue: EPUBNavigationType.landmarks]
        if landmarks.isHidden { attributes[.hidden] = "hidden" }
        return try RichTextXML.element(.nav, attributes: attributes, content: header + list(landmarks.entries))
    }

    private static func valid(_ entry: Landmark) -> Bool {
        guard !tokens(entry.label).isEmpty else { return false }
        guard let href = entry.href else { return entry.roles.isEmpty && !entry.children.isEmpty }
        let roles = entry.roles.map(\.rawValue)
        return !tokens(href).isEmpty && !roles.isEmpty && Set(roles).count == roles.count
            && roles.allSatisfy(PublicationXML.isQualifiedName)
    }

    private static func tokens(_ text: String?) -> [String] {
        text?.split(whereSeparator: \.isWhitespace).map(String.init) ?? []
    }
}
