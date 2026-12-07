public import EBOOKCore
public import Foundation

extension EBOOK {
    /// Returns a copy with the chapter appended to the reading order.
    ///
    /// - Parameters:
    ///   - chapter: Chapter to append to the book.
    public func addingChapter(_ chapter: Document) throws -> Self {
        guard PublicationXML.isNCName(chapter.id), Self.isLocalFilePath(chapter.path) else {
            throw Failure.invalidDocument(chapter.id)
        }
        try checkAvailability(id: chapter.id, path: chapter.path)
        var copy = self
        copy.documents.append(chapter)
        if chapter.readingOrder == .linear, !copy.navigation.isEmpty {
            let target = PublicationURL.href(for: chapter.path)
            copy.navigation.append(.init(title: chapter.title, target: target))
        }
        return copy
    }

    /// - Parameters:
    ///   - id: Identifier used to address this item.
    ///   - title: Title of the publication or content item.
    ///   - path: File or resource path, relative to the publication root where applicable.
    ///   - language: Language tag for the publication or content.
    ///   - readingOrder: Order or linearity of content in the publication.
    ///   - content: Content to store, in document order when supplied as an array.
    public func addingChapter(
        id: String,
        title: String,
        path: String? = nil,
        language: String? = nil,
        readingOrder: ReadingOrder = .linear,
        content: [Node] = []
    ) throws -> Self {
        try addingChapter(
            .init(
                id: id,
                title: title,
                path: path,
                language: language ?? metadata.language,
                readingOrder: readingOrder,
                content: content
            )
        )
    }

    /// Edits a chapter by its document ID. Relative links can be updated in the same closure when changing its path.
    ///
    /// - Parameters:
    ///   - id: Identifier used to address this item.
    ///   - changes: Closure that updates the selected value.
    public func editingChapter(id: String, _ changes: (inout Document) throws -> Void) throws -> Self {
        guard let index = documents.firstIndex(where: { $0.id.utf8.elementsEqual(id.utf8) }) else {
            throw Failure.unknownDocument(id)
        }
        let original = documents[index]
        var copy = self
        try changes(&copy.documents[index])
        let chapter = copy.documents[index]
        if chapter.id != original.id || chapter.path != original.path {
            guard PublicationXML.isNCName(chapter.id), Self.isLocalFilePath(chapter.path) else {
                throw Failure.invalidDocument(chapter.id)
            }
            try checkAvailability(id: chapter.id, path: chapter.path, ignoringDocumentAt: index)
        }
        if chapter.path != original.path || chapter.title != original.title {
            copy.navigation = Self.updatingNavigation(copy.navigation, for: original, with: chapter)
        }
        return copy
    }

    /// Edits an element identified by its XML ID anywhere in the chapter.
    ///
    /// - Parameters:
    ///   - elementID: ID of the element in the selected document.
    ///   - chapterID: ID of the chapter containing the target.
    ///   - changes: Closure that updates the selected value.
    public func editingElement(
        id elementID: String,
        in chapterID: String,
        _ changes: (inout Element) throws -> Void
    ) throws -> Self {
        try editingChapter(id: chapterID) { chapter in
            guard try chapter.root.editFirstElement(id: elementID, changes) else {
                throw Failure.unknownElement(documentID: chapterID, elementID: elementID)
            }
        }
    }

    /// Adds an embedded image to the end of the chapter or to an identified content element.
    ///
    /// - Parameters:
    ///   - id: Identifier used to address this item.
    ///   - data: Bytes of the publication or resource being read or stored.
    ///   - mediaType: MIME type of the content or resource.
    ///   - path: File or resource path, relative to the publication root where applicable.
    ///   - chapterID: ID of the chapter containing the target.
    ///   - elementID: ID of the element in the selected document.
    ///   - alternativeText: Text to use as an accessible alternative to the image.
    public func addingIllustration(
        id: String,
        data: Data,
        mediaType: MediaType,
        path: String? = nil,
        to chapterID: String,
        inElement elementID: String? = nil,
        alternativeText: String = ""
    ) throws -> Self {
        let path = path ?? "images/\(id).\(mediaType.fileExtension ?? "img")"
        guard PublicationXML.isNCName(id), mediaType.isImage, !data.isEmpty, Self.isLocalFilePath(path) else {
            throw Failure.invalidResource(id)
        }
        try checkAvailability(id: id, path: path)

        var copy = try editingChapter(id: chapterID) { chapter in
            guard chapter.mediaType == .xhtml, chapter.root.localName == "html",
                let body = chapter.root[child: "body"]
            else { throw Failure.invalidDocument(chapterID) }
            let image = Node.element(
                Element(
                    "img",
                    attributes: [
                        "xmlns": XMLNamespace.xhtml,
                        "src": PublicationURL.href(for: path, relativeTo: chapter.path), "alt": alternativeText,
                    ]
                )
            )
            if let elementID {
                var contents = body
                guard contents.editFirstElement(id: elementID, { $0.children.append(image) }) else {
                    throw Failure.unknownElement(documentID: chapterID, elementID: elementID)
                }
                chapter.root[child: "body"] = contents
            } else {
                chapter.content.append(image)
            }
        }
        copy.resources.append(.init(id: id, mediaType: mediaType, source: .file(path: path, data: data)))
        return copy
    }

    /// Replaces the bytes of an embedded image in the same media type while retaining its references.
    ///
    /// - Parameters:
    ///   - id: Identifier used to address this item.
    ///   - data: Bytes of the publication or resource being read or stored.
    public func replacingIllustration(id: String, with data: Data) throws -> Self {
        guard let index = resources.firstIndex(where: { $0.id.utf8.elementsEqual(id.utf8) }) else {
            throw Failure.unknownResource(id)
        }
        guard resources[index].mediaType.isImage, !data.isEmpty,
            case let .file(path, _) = resources[index].source
        else { throw Failure.invalidResource(id) }
        var copy = self
        copy.resources[index].source = .file(path: path, data: data)
        return copy
    }

    /// - Parameters:
    ///   - changes: Closure that updates the selected value.
    public func editingMetadata(_ changes: (inout PublicationMetadata) throws -> Void) rethrows -> Self {
        var copy = self
        try changes(&copy.metadata)
        return copy
    }

    /// - Parameters:
    ///   - resourceID: Manifest or resource ID used to find the target.
    public func settingCover(resourceID: String?) throws -> Self {
        if let resourceID {
            guard let resource = resources.first(where: { $0.id.utf8.elementsEqual(resourceID.utf8) }) else {
                throw Failure.unknownResource(resourceID)
            }
            guard resource.mediaType.isImage, case .file = resource.source else {
                throw Failure.invalidResource(resourceID)
            }
        }
        var copy = self
        copy.coverResourceID = resourceID
        return copy
    }
}

extension EBOOK {
    private func checkAvailability(id: String, path: String, ignoringDocumentAt ignoredIndex: Int? = nil) throws {
        for (index, document) in documents.enumerated() where index != ignoredIndex {
            if document.id == id { throw Failure.duplicateID(id) }
            if document.path.caseInsensitiveCompare(path) == .orderedSame { throw Failure.duplicatePath(path) }
        }
        for resource in resources {
            if resource.id == id { throw Failure.duplicateID(id) }
            if case let .file(existingPath, _) = resource.source,
                existingPath.caseInsensitiveCompare(path) == .orderedSame
            {
                throw Failure.duplicatePath(path)
            }
        }
    }

    private static func isLocalFilePath(_ path: String) -> Bool {
        if case let .local(resolved, nil) = PublicationURL.linkDestination(
            PublicationURL.href(for: path),
            relativeTo: "_"
        ) {
            return !path.isEmpty && resolved.utf8.elementsEqual(path.utf8)
        }
        return false
    }

    private static func updatingNavigation(
        _ items: [NavigationItem],
        for previous: Document,
        with chapter: Document
    ) -> [NavigationItem] {
        items.map { item in
            var item = item
            item.children = updatingNavigation(item.children, for: previous, with: chapter)
            guard let target = item.target,
                case let .local(path, fragment) = PublicationURL.linkDestination(target, relativeTo: "_"),
                path.utf8.elementsEqual(previous.path.utf8)
            else { return item }
            if previous.path != chapter.path {
                item.target = PublicationURL.href(for: chapter.path) + (fragment.map(fragmentHref) ?? "")
            }
            if item.title == previous.title { item.title = chapter.title }
            return item
        }
    }
}

extension EBOOK.Element {
    fileprivate mutating func editFirstElement(
        id elementID: String,
        _ changes: (inout Self) throws -> Void
    ) rethrows -> Bool {
        if id?.utf8.elementsEqual(elementID.utf8) == true {
            try changes(&self)
            return true
        }
        for index in children.indices {
            guard var child = children[index].element, try child.editFirstElement(id: elementID, changes) else {
                continue
            }
            children[index] = .element(child)
            return true
        }
        return false
    }
}
