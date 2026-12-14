@_exported public import EBOOKCore

#if canImport(FoundationEssentials)
    public import FoundationEssentials
    import class Foundation.FileHandle
#else
    public import Foundation
#endif

/// An editable FictionBook 2 document. Editing its metadata preserves the original content tree.
/// Copies can be edited independently.
public struct FB2: Sendable, PublicationXPathQueryable {
    public let diagnostics: [Diagnostic]
    public let linkDiagnostics: [LinkDiagnostic]

    public var title: String? { access.withLock { _ in titleElement?.text } }
    public var language: String? { access.withLock { _ in titleInfo?.first("lang")?.text } }

    public var languageTag: LanguageTag? { language.map(LanguageTag.init(rawValue:)) }
    public var publicationIdentifier: PublicationIdentifier? { metadata.publicationIdentifier }

    public var metadata: PublicationMetadata {
        access.withLock { _ in Self.publicationMetadata(in: storage.xml.root) }
    }

    public var description: Description? {
        access.withLock { _ in storage.xml.root.first("description").map(FB2MetadataMarkup.read) }
    }

    public var authors: [Author] {
        access.withLock { _ in titleInfo?.all("author").map(FB2MetadataMarkup.author) ?? [] }
    }
    public var translators: [Author] {
        access.withLock { _ in titleInfo?.all("translator").map(FB2MetadataMarkup.author) ?? [] }
    }
    public var series: [Series] {
        access.withLock { _ in titleInfo?.all("sequence").compactMap(FB2MetadataMarkup.series) ?? [] }
    }
    public var illustrators: [String] {
        access.withLock { _ in
            storage.xml.root.first("description")?.all("custom-info").filter {
                $0.attributes[.infoType] == CustomInfo.illustratorType
            }
            .map(\.text) ?? []
        }
    }

    public var resources: [Resource] {
        access.withLock { _ in
            binaries.values.compactMap { binary -> Resource? in
                guard let id = binary.attributes[.id], let mediaType = binary.attributes[.contentType] else {
                    return nil
                }
                return Resource(id: id, mediaType: mediaType)
            }.sorted { $0.id < $1.id }
        }
    }

    /// Embedded stylesheets in document order.
    public var stylesheets: [Stylesheet] {
        access.withLock { _ in
            storage.xml.root.all(.stylesheet).compactMap { element in
                element.attributes[.type].map { Stylesheet(mediaType: $0, content: element.text) }
            }
        }
    }

    /// The original XLink references. A reference beginning with `#` names an embedded resource.
    public var coverImageReferences: [String] {
        access.withLock { _ in
            (titleInfo?.first("coverpage")?.all(.image) ?? []).compactMap(\.link)
        }
    }

    /// Image links in the reading content, in document order.
    public var imageReferences: [String] {
        access.withLock { _ in
            storage.xml.root.all(.body).flatMap { body in
                FB2DocumentValidator.images(in: body).compactMap(\.link)
            }
        }
    }

    /// Projects one native section into portable reading blocks.
    public func blocks(in location: SectionLocation) throws -> [BookBlock] {
        try access.withLock { _ in
            guard let section = sectionElement(at: location) else { throw Failure.unknownSection(location) }
            return section.bookBlocks(level: location.sectionIndices.count)
        }
    }

    /// Selects referenced binary images in a section, including nested sections.
    public func resources(matching filter: ResourceFilter, in chapterID: String) throws -> [PublicationResource] {
        let references = try access.withLock { _ -> [String] in
            for body in storage.xml.root.all(.body) {
                if let section = body.path(to: { $0.isFB2(.section) && $0.matchesID(chapterID) })?.last {
                    return FB2DocumentValidator.images(in: section).compactMap { $0.link.flatMap(FB2LinkValidator.fragment) }
                }
            }
            throw Failure.unknownResource(chapterID)
        }
        return PublicationResource.ordered(resources(matching: filter), by: references)
    }

    /// The main body and additional bodies, including notes, in document order.
    public var textBodies: [TextBody] {
        access.withLock { _ in
            storage.xml.root.all(.body).enumerated().map { bodyIndex, body in
                TextBody(body, index: bodyIndex)
            }
        }
    }

    /// Finds a section in the main or a secondary body by its XML ID, without the leading `#`.
    ///
    /// - Parameters:
    ///   - id: Identifier used to address this item.
    public func textSection(id: String) -> TextSection? {
        access.withLock { _ in
            func find(in container: PublicationXML.Element, at location: SectionLocation) -> TextSection? {
                if container.isFB2(.section) && container.matchesID(id) {
                    return TextSection(container, location: location)
                }
                for (index, section) in container.all(.section).enumerated() {
                    if let match = find(in: section, at: location.appending(index)) { return match }
                }
                return nil
            }
            return storage.xml.root.all(.body).enumerated().lazy.compactMap { index, body in
                find(in: body, at: SectionLocation(bodyIndex: index, sectionIndices: []))
            }.first
        }
    }

    /// Resolves a local note reference to its formatted content and return links.
    ///
    /// - Parameters:
    ///   - reference: Note reference to resolve.
    public func resolveNote(_ reference: RichText.Inline) throws -> ResolvedNote {
        try access.withLock { _ in
            guard reference.kind == .link, let href = reference.href, !href.isEmpty else {
                throw NoteResolutionError.invalidReference(reference.href)
            }
            guard href.hasPrefix("#") else { throw NoteResolutionError.externalReference(href) }
            guard let id = FB2LinkValidator.fragment(from: href) else {
                throw NoteResolutionError.invalidReference(href)
            }
            return try FB2NoteReader(root: storage.xml.root).resolve(id: id)
        }
    }

    func writeResource(id: String, to handle: FileHandle) throws {
        try access.withLock { _ in
            guard let binary = binaries[Array(id.utf8)] else { throw Failure.unknownResource(id) }
            let valid = try FB2DocumentValidator.streamBinary(binary) { try handle.write(contentsOf: $0) }
            guard valid else { throw Failure.invalidResource(id) }
        }
    }

    package struct ChapterInfo: Sendable {
        package let id: String?
        package let title: String?
        package let index: Int
    }

    package var chapterIndex: [ChapterInfo] {
        access.withLock { _ in
            storage.chapters.enumerated().map { index, section in
                ChapterInfo(id: section.attributes[.id], title: section.first(.title)?.text, index: index)
            }
        }
    }

    package func readChapter<T: Sendable>(_ index: Int, transform: (PublicationXML.Element) -> T) throws -> T {
        try access.withLock { _ in
            guard storage.chapters.indices.contains(index) else {
                throw Failure.unknownResource(String(index))
            }
            return transform(storage.chapters[index])
        }
    }

    /// Returns the decoded bytes for an embedded `binary` element's ID.
    ///
    /// - Parameters:
    ///   - id: Identifier used to address this item.
    public func resourceData(id: String) throws -> Data {
        try access.withLock { _ in
            guard let binary = binaries[Array(id.utf8)] else { throw Failure.unknownResource(id) }
            guard let data = FB2DocumentValidator.decodeBinary(binary) else { throw Failure.invalidResource(id) }
            return data
        }
    }

    /// Returns an embedded resource with its MIME type and decoded contents.
    ///
    /// - Parameters:
    ///   - id: Identifier used to address this item.
    public func attachment(id: String) throws -> Attachment {
        try access.withLock { _ in
            guard let binary = binaries[Array(id.utf8)] else { throw Failure.unknownResource(id) }
            guard let mediaType = binary.attributes[.contentType],
                let data = FB2DocumentValidator.decodeBinary(binary)
            else {
                throw Failure.invalidResource(id)
            }
            return Attachment(id: id, mediaType: mediaType, data: data)
        }
    }

    /// Changes the existing `book-title`, preserving attributes such as `xml:lang`.
    ///
    /// - Parameters:
    ///   - title: Title of the publication or content item.
    public mutating func replaceTitle(with title: String) throws {
        try ensureUniqueStorage()
        try access.withLock { _ in
            guard titleElement?.replaceText(with: title) == true else { throw Failure.invalidReplacementTitle }
        }
    }

    /// Replaces a poem at a zero-based index in `TextSection.blocks`.
    ///
    /// - Parameters:
    ///   - section: FictionBook section to add or location of the containing section.
    ///   - index: Zero-based position in the relevant ordered collection.
    ///   - poem: Poem to place at the selected location.
    public mutating func replacePoem(in section: SectionLocation, at index: Int, with poem: Poem) throws {
        try replaceBlock(.poem(poem), tag: "poem", in: section, at: index)
    }

    /// Replaces a citation at a zero-based index in `TextSection.blocks`.
    ///
    /// - Parameters:
    ///   - section: FictionBook section to add or location of the containing section.
    ///   - index: Zero-based position in the relevant ordered collection.
    ///   - citation: Citation to place at the selected location.
    public mutating func replaceCitation(in section: SectionLocation, at index: Int, with citation: Citation) throws {
        try replaceBlock(.citation(citation), tag: "cite", in: section, at: index)
    }

    /// Replaces a table at a zero-based index in `TextSection.blocks`.
    ///
    /// - Parameters:
    ///   - section: FictionBook section to add or location of the containing section.
    ///   - index: Zero-based position in the relevant ordered collection.
    ///   - table: Table to place at the selected location.
    public mutating func replaceTable(in section: SectionLocation, at index: Int, with table: Table) throws {
        try replaceBlock(.table(table), tag: "table", in: section, at: index)
    }

    /// Queries the native FictionBook document.
    public func evaluateXPath(
        _ query: borrowing PublicationXPath, variables: PublicationXPath.Variables = [:]
    ) throws -> PublicationXPath.Result {
        try access.withLock { _ in try storage.xml.evaluateXPath(query, variables: variables) }
    }

    // MARK: - Internal operations

    init(xmlData: Data, mode: ReadingMode) throws {
        let xml: PublicationXML
        do {
            xml = try PublicationXML(data: xmlData)
        } catch let error as PublicationXML.ParseError {
            if error.isEntityDeclaration {
                throw Failure.unsupportedXMLEntityDeclaration(line: error.line, column: error.column)
            }
            throw Failure.invalidXML(line: error.line, column: error.column)
        }
        try self.init(document: xml, mode: mode)
    }

    init(document xml: consuming PublicationXML, mode: ReadingMode) throws {
        guard xml.root.isFB2("FictionBook") else { throw Failure.notFictionBook }
        let index = FB2DocumentValidator.indexBinaries(in: xml.root)
        self.diagnostics =
            FB2DocumentValidator.validate(xml.root, binaryIDs: Set(index.binaries.keys)) + index.diagnostics
        self.linkDiagnostics = FB2LinkValidator.validate(xml.root)
        self.storage = Storage(xml: xml, binaries: index.binaries)
        if mode == .strict && !diagnostics.isEmpty {
            throw Failure.invalidBook(diagnostics)
        }
        if mode == .strict && !linkDiagnostics.isEmpty { throw Failure.invalidLinks(linkDiagnostics) }
    }

    func serializedXML() throws -> Data {
        try access.withLock { _ in
            guard diagnostics.isEmpty else { throw Failure.invalidBook(diagnostics) }
            guard linkDiagnostics.isEmpty else { throw Failure.invalidLinks(linkDiagnostics) }
            return try storage.xml.serialized()
        }
    }

    func makeEditor() throws -> Editor {
        try access.withLock { _ in try Editor(document: storage.xml.cloned()) }
    }

    package func readBodies<Result: Sendable>(_ transform: ([PublicationXML.Element]) -> Result) -> Result {
        access.withLock { _ in transform(storage.xml.root.all(.body)) }
    }

    // MARK: - Private state

    private var storage: Storage
    private var access: AdaptiveLock<Void> { storage.access }
    private var binaries: [[UInt8]: PublicationXML.Element] { storage.binaries }

    // All access to the XML tree and its indexed elements is protected by the lock.
    private final class Storage: @unchecked Sendable {
        let access = AdaptiveLock(())
        let xml: PublicationXML
        let binaries: [[UInt8]: PublicationXML.Element]
        lazy var chapters = xml.root.first(.body)?.all(.section) ?? []

        init(xml: consuming PublicationXML, binaries: [[UInt8]: PublicationXML.Element]) {
            self.xml = xml
            self.binaries = binaries
        }
    }
}

// MARK: - Private implementation

extension FB2 {
    private mutating func ensureUniqueStorage() throws {
        if !isKnownUniquelyReferenced(&storage) {
            storage = try access.withLock { _ in
                let copy = try storage.xml.cloned()
                let index = FB2DocumentValidator.indexBinaries(in: copy.root, validating: false)
                return Storage(xml: copy, binaries: index.binaries)
            }
        }
    }

    private var titleInfo: PublicationXML.Element? { storage.xml.root.first("description")?.first("title-info") }
    private var titleElement: PublicationXML.Element? { titleInfo?.first("book-title") }

    private func sectionElement(at location: SectionLocation) -> PublicationXML.Element? {
        let bodies = storage.xml.root.all(.body)
        guard bodies.indices.contains(location.bodyIndex), !location.sectionIndices.isEmpty else { return nil }
        var element = bodies[location.bodyIndex]
        for index in location.sectionIndices {
            let sections = element.all(.section)
            guard sections.indices.contains(index) else { return nil }
            element = sections[index]
        }
        return element
    }

    private mutating func replaceBlock(
        _ block: Section.Block,
        tag: String,
        in location: SectionLocation,
        at index: Int
    ) throws {
        try ensureUniqueStorage()
        try access.withLock { _ in
            guard diagnostics.isEmpty else { throw Failure.invalidBook(diagnostics) }
            guard linkDiagnostics.isEmpty else { throw Failure.invalidLinks(linkDiagnostics) }
            guard let section = sectionElement(at: location) else { throw Failure.unknownSection(location) }
            let blocks = FB2BlockMarkup.sectionBlocks(in: section)
            guard blocks.indices.contains(index), blocks[index].isFB2(tag) else {
                throw Failure.unexpectedSectionBlock(section: location, index: index, expectedElement: tag)
            }

            let original = blocks[index]
            var writer = FB2ContentWriter()
            let markup = try writer.block(block)
            // Declare the namespaces locally so replacement also works in books with prefixed FB2 elements.
            let fragment =
                "<\(tag) xmlns=\"\(FB2TextMarkup.namespace)\" xmlns:xlink=\"\(FB2TextMarkup.xlink)\""
                + markup.dropFirst(tag.count + 1)
            let replacement: PublicationXML.Element
            do {
                replacement = try PublicationXML(data: Data(fragment.utf8)).root
            } catch let error as PublicationXML.ParseError {
                throw Failure.invalidXML(line: error.line, column: error.column)
            }
            let newIDs = Set(writer.identifiers.map { Array($0.utf8) })
            if let duplicate = duplicateID(in: storage.xml.root, excluding: original, ids: newIDs) {
                throw CreationError.duplicateContentIdentifier(duplicate)
            }
            // Validate the prospective tree before mutating it. Reattaching detached
            // nodes would add namespace declarations even when the edit is rejected.
            let change = FB2BlockReplacement(original: original, replacement: replacement)
            let diagnostics = FB2DocumentValidator.validate(
                storage.xml.root, binaryIDs: Set(binaries.keys), change: change
            )
            guard diagnostics.isEmpty else { throw Failure.invalidBook(diagnostics) }
            let links = FB2LinkValidator.validate(storage.xml.root, change: change)
            guard links.isEmpty else { throw Failure.invalidLinks(links) }
            try section.replaceChild(original, with: replacement)
        }
    }

    private func duplicateID(
        in element: PublicationXML.Element,
        excluding original: PublicationXML.Element,
        ids: Set<[UInt8]>
    ) -> String? {
        guard element != original, !ids.isEmpty else { return nil }
        if let id = element.attributes[.id] ?? element.attributes[.xmlID], ids.contains(Array(id.utf8)) { return id }
        return element.elements.lazy.compactMap { self.duplicateID(in: $0, excluding: original, ids: ids) }.first
    }
}
