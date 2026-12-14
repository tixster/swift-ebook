import EBOOKCore
public import FB2
import Foundation

extension EBOOK {
    /// Creates a `EBOOK` value.
    ///
    /// - Parameters:
    ///   - book: Publication to import or edit.
    public init(fb2 book: FB2) throws {
        let metadata = book.metadata
        let usedIDs = Set(book.resources.map(\.id))
        var documentIDs = usedIDs
        let bodies = book.readBodies { $0.map { Element($0, standalone: true) } }
        let nativeChapters = bodies.enumerated().flatMap { bodyIndex, body in
            let sections = body.elements.filter { $0.tag == .section }
            let preamble = body.children.filter { $0.element?.tag != .section }
            let fallback = body[child: .title]?.text ?? body.attributes[.name] ?? metadata.title
            let readingOrder: ReadingOrder = bodyIndex == 0 ? .linear : .nonLinear
            return sections.enumerated().map { index, section -> Document in
                // Preserve a decorative title rule as body content, outside the navigation label.
                var section = section
                if let index = section.children.firstIndex(where: { $0.element?.tag == .title }),
                    var heading = section.children[index].element, heading.elements.count > 1,
                    let last = heading.children.lastIndex(where: { $0.element != nil }),
                    let rule = heading.children[last].element, rule.tag == .p,
                    rule.text == BookBlock.fallbackRule, rule.inlineStyle[.textAlignment] == "center"
                {
                    heading.children.remove(at: last)
                    section.children[index] = .element(heading)
                    section.children.insert(.element(rule), at: index + 1)
                }
                let rawID = section.id.flatMap { PublicationXML.isNCName($0) ? $0 : nil }
                let id = Self.allocateID(rawID ?? "chapter-\(bodyIndex + 1)-\(index + 1)", used: &documentIDs)
                let title = section[child: .title]?.text ?? (index == 0 ? fallback : nil) ?? "Chapter \(index + 1)"
                var fragment = body
                if body.attributes[.name] == "notes", index == 1, section[child: .section] != nil {
                    fragment.attributes[.name] = "comments"
                }
                fragment.children = (index == 0 ? preamble : []) + [.element(section)]
                return Document(id: id, title: title, readingOrder: readingOrder, root: fragment)
            }
        }

        var resources: [Resource] = []
        var assetIDs = documentIDs
        for (index, sheet) in book.stylesheets.enumerated() {
            let id = Self.allocateID("stylesheet-\(index + 1)", used: &assetIDs)
            resources.append(
                .init(
                    id: id,
                    mediaType: .init(rawValue: sheet.mediaType),
                    source: .file(path: "styles/\(id).css", data: Data(sheet.content.utf8))
                )
            )
        }
        for (index, asset) in book.resources.enumerated() {
            let filename = Self.assetFilename(
                index: index + 1,
                id: asset.id,
                mediaType: .init(rawValue: asset.mediaType)
            )
            resources.append(
                .init(
                    id: asset.id,
                    mediaType: .init(rawValue: asset.mediaType),
                    source: .file(path: "assets/" + filename, data: try book.resourceData(id: asset.id))
                )
            )
        }

        let cover = book.coverImageReferences.first.flatMap(Self.fragmentID)

        let contentImport = FB2ContentImport(chapters: nativeChapters, resources: resources)
        let documents = nativeChapters.map { chapter in
            var document = chapter
            document.root = contentImport.root(for: chapter, language: metadata.language ?? "und")
            return document
        }
        let navigation = nativeChapters.filter { $0.readingOrder == .linear }.map(contentImport.navigation(for:))
        self.init(
            metadata: metadata,
            documents: documents,
            resources: resources,
            navigation: navigation,
            coverResourceID: cover
        )
    }

    /// Creates a validated FictionBook. XHTML structures are projected into the closest FB2 representation.
    public func fb2() throws -> FB2 {
        let copy = try resolvingResources()
        return try copy.fb2(using: FB2Projection(book: copy))
    }

    func fb2(using conversion: FB2Projection) throws -> FB2 {
        let bodies = try conversion.bodies(for: documents)
        let assets = conversion.binaries.map { id, asset, data in
            Element(
                .binary,
                text: data.base64EncodedString(),
                attributes: [
                    MarkupAttribute.id.rawValue: id, "content-type": asset.mediaType.rawValue,
                ]
            )
        }
        let styles = resources.compactMap { asset -> Element? in
            guard asset.mediaType == .css, case let .file(_, data) = asset.source else { return nil }
            return Element(
                .stylesheet,
                text: String(decoding: data, as: UTF8.self),
                attributes: ["type": asset.mediaType.rawValue]
            )
        }
        let description = try FB2Metadata.write(self, conversion: conversion)
        let root = Element(
            "FictionBook",
            attributes: ["xmlns": XMLNamespace.fictionBook, "xmlns:xlink": XMLNamespace.xlink],
            children: (styles + [description] + bodies + assets).map(Node.element)
        )
        return try FB2(data: root.data())
    }
}

extension EBOOK {
    static func allocateID(_ preferred: String, used: inout Set<String>) -> String {
        if used.insert(preferred).inserted { return preferred }
        var suffix = 2
        while !used.insert("\(preferred)-\(suffix)").inserted { suffix += 1 }
        return "\(preferred)-\(suffix)"
    }

    static func fragmentID(_ href: String) -> String? {
        guard href.hasPrefix("#") else { return nil }
        let id = String(href.dropFirst())
        return id.removingPercentEncoding ?? id
    }

    private static func assetFilename(index: Int, id: String, mediaType: MediaType) -> String {
        let inferred = mediaType.fileExtension
        let candidate = id.split(separator: ".").last.map(String.init)
        let suffix =
            inferred ?? candidate.flatMap { value in
                value.utf8.allSatisfy { (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0) }
                    && id.contains(".") ? value : nil
            } ?? "bin"
        return "resource-\(index).\(suffix)"
    }
}
