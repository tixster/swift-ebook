import EBOOKCore

#if canImport(FoundationEssentials)
    import FoundationEssentials
#else
    import Foundation
#endif

struct EPUBLinkValidator {
    private static let xhtml = XMLNamespace.xhtml
    private static let ncx = XMLNamespace.ncx
    private static let svg = XMLNamespace.svg
    private static let dtbook = XMLNamespace.dtbook
    private static let xlink = XMLNamespace.xlink
    private static let xmlTypes: Set<String> = [
        PublicationMediaType.html.rawValue, MediaType.xhtml, MediaType.ncx, MediaType.svg, MediaType.dtbook, MediaType.legacyOEB,
    ]

    private struct Document {
        let anchors: Set<[UInt8]>
        let duplicateIDs: [String]
        let links: [String]
        let base: String?

        init(_ root: PublicationXML.Element) {
            var ids: Set<[UInt8]> = []
            var names: Set<[UInt8]> = []
            var repeatedIDs: Set<[UInt8]> = []
            var duplicateIDs: [String] = []
            var links: [String] = []

            func record(_ id: String) {
                guard !id.isEmpty else { return }
                let key = Array(id.utf8)
                if !ids.insert(key).inserted, repeatedIDs.insert(key).inserted {
                    duplicateIDs.append(id)
                }
            }

            func visit(_ element: PublicationXML.Element) {
                let id = element.attributes[.id]
                if let id { record(id) }
                if let xmlID = element.attributes[.xmlID], id?.utf8.elementsEqual(xmlID.utf8) != true {
                    record(xmlID)
                }
                if element.matches(.a, in: xhtml), let name = element.attributes[.name] {
                    names.insert(Array(name.utf8))
                }

                switch (element.namespace ?? "", element.localName) {
                case (xhtml, "a"), (xhtml, "area"), (dtbook, "a"), (svg, "a"):
                    if let href = element.attributes[.href] ?? element.attribute(.href, in: xlink) {
                        links.append(href)
                    }
                case (ncx, "content"):
                    if let href = element.attributes[.src] { links.append(href) }
                default: break
                }
                for child in element.elements { visit(child) }
            }

            visit(root)
            self.anchors = ids.union(names)
            self.duplicateIDs = duplicateIDs
            self.links = links
            self.base = XHTMLTextMarkup.baseHref(in: root)
        }
    }

    private let archive: EPUBArchive
    private let protectedPaths: Set<String>
    private let documentPaths: [String]
    private let mediaTypes: [String: String]
    private var documents: [String: Document] = [:]
    private var unreadable: Set<String> = []
    private var diagnostics: [LinkDiagnostic] = []

    init(archive: EPUBArchive, resources: [EPUB.Resource], protectedPaths: Set<String>) {
        self.archive = archive
        self.protectedPaths = protectedPaths
        var mediaTypes: [String: String] = [:]
        var paths: [String] = []
        for resource in resources {
            guard case let .archive(path) = resource.location else { continue }
            mediaTypes[path] = resource.mediaType
            if Self.xmlTypes.contains(resource.mediaType), !protectedPaths.contains(path), archive.contains(path) {
                paths.append(path)
            }
        }
        self.mediaTypes = mediaTypes
        self.documentPaths = paths
    }

    mutating func validate(
        guide: [EPUB.GuideReference],
        collectionHrefs: [String],
        packagePath: String
    ) -> [LinkDiagnostic] {
        for entry in guide { validate(entry.href, from: packagePath, relativeTo: packagePath) }
        for href in collectionHrefs { validate(href, from: packagePath, relativeTo: packagePath) }
        for path in documentPaths {
            guard let document = document(at: path) else { continue }
            let base: String
            if let href = document.base {
                switch EPUBArchive.linkDestination(href, relativeTo: path, allowDirectory: true) {
                case .external:
                    continue
                case let .local(path, _):
                    base = path
                case .invalid:
                    diagnostics.append(LinkDiagnostic(code: .invalidReference, source: path, href: href))
                    continue
                }
            } else {
                base = path
            }
            for href in document.links { validate(href, from: path, relativeTo: base) }
        }
        return diagnostics
    }

    mutating func validateNavigationLinks(
        _ hrefs: [String],
        from source: String,
        relativeTo base: String
    ) -> [LinkDiagnostic] {
        for href in hrefs { validate(href, from: source, relativeTo: base) }
        return diagnostics
    }

    private mutating func validate(_ href: String, from source: String, relativeTo base: String) {
        switch EPUBArchive.linkDestination(href, relativeTo: base) {
        case .external:
            return
        case .invalid:
            diagnostics.append(LinkDiagnostic(code: .invalidReference, source: source, href: href))
        case let .local(path, fragment):
            let target = fragment.map { "\(path)#\($0)" } ?? path
            guard archive.contains(path) else {
                diagnostics.append(LinkDiagnostic(code: .missingDocument, source: source, href: href, target: target))
                return
            }
            guard let fragment, !fragment.isEmpty, !Self.isNonAnchorFragment(fragment),
                isXML(path), !protectedPaths.contains(path), let document = document(at: path)
            else { return }
            if !document.anchors.contains(Array(fragment.utf8)) {
                diagnostics.append(LinkDiagnostic(code: .missingAnchor, source: source, href: href, target: target))
            }
        }
    }

    private mutating func document(at path: String) -> Document? {
        if let document = documents[path] { return document }
        if unreadable.contains(path) { return nil }
        do {
            let document = Document(try archive.xml(path, html: mediaTypes[path] == PublicationMediaType.html.rawValue).root)
            documents[path] = document
            diagnostics += document.duplicateIDs.map { id in
                LinkDiagnostic(code: .duplicateAnchor, source: path, target: "\(path)#\(id)")
            }
            return document
        } catch {
            unreadable.insert(path)
            diagnostics.append(LinkDiagnostic(code: .unreadableDocument, source: path))
            return nil
        }
    }

    private func isXML(_ path: String) -> Bool {
        if let type = mediaTypes[path] { return Self.xmlTypes.contains(type) }
        let path = path.lowercased()
        return [".xhtml", ".html", ".htm", ".svg", ".xml", ".ncx"].contains { path.hasSuffix($0) }
    }

    private static func isNonAnchorFragment(_ fragment: String) -> Bool {
        (fragment.hasPrefix("epubcfi(") || fragment.hasPrefix("svgView(")) && fragment.hasSuffix(")")
    }
}
