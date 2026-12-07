import EBOOKCore

struct EPUBMediaOverlayReader {
    typealias Overlay = EPUB.MediaOverlay
    typealias Diagnostic = EPUB.Diagnostic
    typealias Element = PublicationXML.Element

    static let smilNamespace = XMLNamespace.smil
    static let epubNamespace = XMLNamespace.epub
    private let archive: EPUBArchive
    private let resources: [EPUB.Resource.Location: EPUB.Resource]
    private let protectedPaths: Set<String>
    private var anchors: [String: Set<[UInt8]>] = [:]

    init(archive: EPUBArchive, resources: [EPUB.Resource], protectedPaths: Set<String>) {
        self.archive = archive
        self.resources = Dictionary(uniqueKeysWithValues: resources.map { ($0.location, $0) })
        self.protectedPaths = protectedPaths
    }

    mutating func read(_ resource: EPUB.Resource) throws -> (overlay: Overlay?, diagnostics: [Diagnostic]) {
        guard resource.mediaType == MediaType.smil, case let .archive(path) = resource.location else {
            return (nil, [.init(code: .invalidMediaOverlayAssociation, context: resource.id)])
        }
        guard !protectedPaths.contains(path) else { throw EPUB.Failure.encryptedResource(path) }
        let root = try archive.xml(path).root
        let namespace = root.namespace ?? ""
        guard root.localName == "smil", [Self.smilNamespace, XMLNamespace.smilHTTPS].contains(namespace),
            root.attributes["version"] == "3.0", let body = root.first("body", in: namespace)
        else {
            return (nil, [.init(code: .invalidMediaOverlayDocument, context: path)])
        }

        var context = DocumentContext(id: resource.id, path: path, namespace: namespace)
        let rootChildren = root.elements.map { $0.namespace == namespace ? $0.localName : "" }
        if rootChildren != ["body"] && rootChildren != ["head", "body"] {
            context.report(.invalidMediaOverlayDocument, at: "smil")
        }
        if let head = root.first("head", in: namespace),
            !head.elements.isEmpty && (head.elements.count != 1 || head.first("metadata", in: namespace) == nil)
        {
            context.report(.invalidMediaOverlayDocument, at: "smil/head")
        }
        context.registerID(root.attributes["id"], at: "smil")
        context.registerID(body.attributes["id"], at: "body")
        let target = body.attribute("textref", in: Self.epubNamespace).flatMap {
            textTarget($0, at: "body/@epub:textref", context: &context)
        }
        let nodes = readNodes(body, at: "body", context: &context)
        if body.elements.isEmpty { context.report(.invalidMediaOverlayDocument, at: "body") }
        return (
            Overlay(
                id: resource.id,
                path: path,
                nodes: nodes,
                rootID: root.attributes["id"],
                bodyID: body.attributes["id"],
                bodyText: target,
                bodyTypes: Self.types(of: body),
                vocabularyPrefixes: root.attribute("prefix", in: Self.epubNamespace)
            ), context.diagnostics
        )
    }

    private mutating func readNodes(
        _ element: Element,
        at path: String,
        context: inout DocumentContext
    ) -> [Overlay.Node] {
        var nodes: [Overlay.Node] = []
        for (index, child) in element.elements.enumerated() {
            let location = "\(path)/\(child.localName)[\(index + 1)]"
            guard child.namespace == context.namespace else {
                context.report(.invalidMediaOverlayDocument, at: location)
                continue
            }
            context.registerID(child.attributes["id"], at: location)
            switch child.localName {
            case "seq":
                let target = textTarget(
                    child.attribute("textref", in: Self.epubNamespace),
                    at: location,
                    context: &context
                )
                let children = readNodes(child, at: location, context: &context)
                if child.elements.isEmpty { context.report(.invalidMediaOverlayDocument, at: location) }
                if let target, !children.isEmpty {
                    nodes.append(
                        .sequence(
                            .init(
                                text: target,
                                nodes: children,
                                id: child.attributes["id"],
                                types: Self.types(of: child)
                            )
                        )
                    )
                } else {
                    nodes.append(contentsOf: children)
                }
            case "par":
                if let segment = readSegment(child, at: location, context: &context) { nodes.append(.segment(segment)) }
            default:
                context.report(.invalidMediaOverlayDocument, at: location)
            }
        }
        return nodes
    }

    private mutating func readSegment(
        _ element: Element,
        at path: String,
        context: inout DocumentContext
    ) -> Overlay.Segment? {
        let textElements = element.all("text", in: context.namespace)
        let audioElements = element.all("audio", in: context.namespace)
        guard let text = textElements.first, textElements.count == 1, audioElements.count <= 1,
            element.elements.count == textElements.count + audioElements.count,
            text.elements.isEmpty, audioElements.first?.elements.isEmpty != false
        else {
            context.report(.invalidMediaOverlayDocument, at: path)
            return nil
        }
        context.registerID(text.attributes["id"], at: path + "/text")
        let target = textTarget(text.attributes["src"], at: path + "/text/@src", context: &context)
        let audio = audioElements.first.flatMap { audioClip($0, at: path + "/audio", context: &context) }
        guard let target, audioElements.isEmpty || audio != nil else { return nil }
        return .init(
            text: target,
            audio: audio,
            id: element.attributes["id"],
            textID: text.attributes["id"],
            types: Self.types(of: element)
        )
    }

    private mutating func textTarget(
        _ href: String?,
        at path: String,
        context: inout DocumentContext
    ) -> Overlay.TextTarget? {
        guard let href, !href.isEmpty, !href.hasPrefix("#"),
            case let .local(file, fragment) = EPUBArchive.linkDestination(href, relativeTo: context.path),
            let resource = resources[.archive(path: file)], resource.mediaOverlayID == context.id,
            EPUBMediaOverlayPackage.isContentDocument(resource.mediaType), archive.contains(file)
        else {
            context.report(.invalidMediaOverlayReference, at: path, value: href)
            return nil
        }
        if !protectedPaths.contains(file) {
            guard let available = anchorIDs(in: file, mediaType: resource.mediaType) else {
                context.report(.invalidMediaOverlayReference, at: path, value: href)
                return nil
            }
            if let fragment, !fragment.isEmpty, !fragment.hasPrefix("epubcfi("),
                !(resource.mediaType == MediaType.svg && fragment.hasPrefix("svgView(")),
                !available.contains(Array(fragment.utf8))
            {
                context.report(.missingMediaOverlayAnchor, at: path, value: href)
                return nil
            }
        }
        return .init(resourceID: resource.id, fragment: fragment)
    }

    private func audioClip(_ element: Element, at path: String, context: inout DocumentContext) -> Overlay.AudioClip? {
        context.registerID(element.attributes["id"], at: path)
        guard let href = element.attributes["src"], !href.isEmpty, !href.hasPrefix("#") else {
            context.report(.invalidMediaOverlayReference, at: path + "/@src")
            return nil
        }
        let resource: EPUB.Resource?
        switch EPUBArchive.linkDestination(href, relativeTo: context.path) {
        case let .local(file, _): resource = archive.contains(file) ? resources[.archive(path: file)] : nil
        case .external: resource = resources[.remote(href: href)]
        case .invalid: resource = nil
        }
        guard let resource, EPUBMediaOverlayPackage.isAudio(resource.mediaType) else {
            context.report(.invalidMediaOverlayReference, at: path + "/@src", value: href)
            return nil
        }

        let start = element.attributes["clipBegin"]
        let end = element.attributes["clipEnd"]
        let beginSeconds = start.flatMap(EPUBSMILClock.parse)
        let endSeconds = end.flatMap(EPUBSMILClock.parse)
        guard start == nil || beginSeconds != nil else {
            context.report(.invalidMediaOverlayClock, at: path + "/@clipBegin", value: start)
            return nil
        }
        guard end == nil || (endSeconds.map { $0 > (beginSeconds ?? 0) } == true) else {
            context.report(.invalidMediaOverlayClock, at: path + "/@clipEnd", value: end)
            return nil
        }
        return .init(
            resourceID: resource.id,
            clipBegin: beginSeconds,
            clipEnd: endSeconds,
            id: element.attributes["id"]
        )
    }

    private mutating func anchorIDs(in path: String, mediaType: String) -> Set<[UInt8]>? {
        if let cached = anchors[path] { return cached }
        guard let root = try? archive.xml(path).root else { return nil }
        let isXHTML = mediaType == MediaType.xhtml && root.matches("html", in: XHTMLTextMarkup.namespace)
        let isSVG = mediaType == MediaType.svg && root.matches("svg", in: XMLNamespace.svg)
        guard isXHTML || isSVG else { return nil }
        var ids: Set<[UInt8]> = []
        func visit(_ element: Element) {
            for attribute in ["id", "xml:id"] {
                if let id = element.attributes[attribute] { ids.insert(Array(id.utf8)) }
            }
            for child in element.elements { visit(child) }
        }
        visit(root)
        anchors[path] = ids
        return ids
    }

    private static func types(of element: Element) -> [String] {
        element.attribute("type", in: epubNamespace)?.split(whereSeparator: \.isWhitespace).map(String.init) ?? []
    }

    private struct DocumentContext {
        let id: String
        let path: String
        let namespace: String
        private(set) var diagnostics: [Diagnostic] = []
        private var ids: Set<[UInt8]> = []

        init(id: String, path: String, namespace: String) {
            self.id = id
            self.path = path
            self.namespace = namespace
        }

        mutating func report(_ code: Diagnostic.Code, at location: String, value: String? = nil) {
            let suffix = value.map { " (\($0))" } ?? ""
            diagnostics.append(.init(code: code, context: "\(path)/\(location)\(suffix)"))
        }

        mutating func registerID(_ id: String?, at location: String) {
            guard let id else { return }
            if !PublicationXML.isNCName(id) || !ids.insert(Array(id.utf8)).inserted {
                report(.invalidMediaOverlayDocument, at: location + "/@id", value: id)
            }
        }
    }
}
