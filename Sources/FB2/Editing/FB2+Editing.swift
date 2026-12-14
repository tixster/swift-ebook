import EBOOKCore

#if canImport(FoundationEssentials)
    import FoundationEssentials
#else
    import Foundation
#endif

extension FB2 {
    /// Applies a batch of edits to a snapshot and returns a new, strictly validated book.
    ///
    /// - Parameters:
    ///   - changes: Closure that updates the selected value.
    public func edit(_ changes: (Editor) throws -> Void) throws -> FB2 {
        let editor = try makeEditor()
        try changes(editor)
        return try FB2(document: editor.finalizedDocument(), mode: .strict)
    }

    /// The top-level sections of the main body, including sections without an XML ID.
    public var mainSections: [TextSection] { textBodies.first?.sections ?? [] }

    public final class Editor {
        /// Errors the operation can report.
        public enum Failure: Error, Equatable {
            /// The FictionBook description is missing.
            case missingDescription
            /// The selected container cannot hold the section.
            case invalidSectionContainer(SectionLocation)
            /// The supplied section index is out of range.
            case invalidSectionIndex(Int)
            /// The supplied fragment cannot be inserted into the document.
            case invalidFragment
            /// The section already contains blocks and cannot accept child sections there.
            case sectionContainsBlocks(SectionLocation)
        }

        private let document: PublicationXML
        private var bodiesWithRemovedSections: [PublicationXML.Element] = []

        init(document: consuming PublicationXML) {
            self.document = document
        }

        public var description: Description? { document.root.first("description").map(FB2MetadataMarkup.read) }

        public var textBodies: [TextBody] {
            document.root.all(.body).enumerated().map { TextBody($0.element, index: $0.offset) }
        }

        public var mainSections: [TextSection] { textBodies.first?.sections ?? [] }

        /// Changes individual FB2 metadata fields, including optional fields and repeatable entries.
        ///
        /// - Parameters:
        ///   - changes: Closure that updates the selected value.
        @discardableResult
        public func editMetadata(_ changes: (inout Description) throws -> Void) throws -> Self {
            guard let element = document.root.first("description") else { throw Failure.missingDescription }
            let previous = FB2MetadataMarkup.read(element)
            var updated = previous
            try changes(&updated)
            guard updated != previous else { return self }

            let genres = Set(
                (previous.titleInfo?.genres ?? []).map(\.code) + (previous.sourceTitleInfo?.genres ?? []).map(\.code)
            )
            var baselineWriter = FB2ContentWriter()
            let baseline = try Self.element(
                FB2MetadataMarkup.write(previous, cover: nil, writer: &baselineWriter, legacyGenres: genres)
            )
            let reserved = Self.identifiers(in: document.root)
            var writer = FB2ContentWriter(bodies: [], description: updated, attachments: [], reservedIDs: reserved)
            let replacement = try Self.element(
                FB2MetadataMarkup.write(updated, cover: nil, writer: &writer, legacyGenres: genres)
            )
            let additions = try Self.additions(from: &writer)
            let externalIDs = Self.identifiers(in: document.root, excluding: element)
            try Self.validateIDs(writer.identifiers, against: externalIDs)
            try Self.updateMetadata(in: element, before: baseline, after: replacement)
            try insert(additions)
            return self
        }

        /// Replaces the entire description. Use this to supply missing required metadata.
        ///
        /// - Parameters:
        ///   - value: Value to encode or store.
        @discardableResult
        public func replaceDescription(with value: Description) throws -> Self {
            let old = document.root.first("description")
            let reserved = Self.identifiers(in: document.root, excluding: old)
            var writer = FB2ContentWriter(bodies: [], description: value, attachments: [], reservedIDs: reserved)
            let replacement = try Self.element(FB2MetadataMarkup.write(value, cover: nil, writer: &writer))
            let additions = try Self.additions(from: &writer)
            try Self.validateIDs(writer.identifiers, against: reserved)
            if let old {
                try document.root.replaceChild(old, with: replacement)
            } else {
                try document.root.insertChild(replacement, before: document.root.first(.body))
            }
            try insert(additions)
            return self
        }

        /// Edits just the title text and retains the original title attributes.
        ///
        /// - Parameters:
        ///   - title: Title of the publication or content item.
        @discardableResult
        public func setTitle(_ title: String) throws -> Self {
            guard title.contains(where: { !$0.isWhitespace }),
                document.root.first("description")?.first("title-info")?.first("book-title")?.replaceText(with: title)
                    == true
            else { throw FB2.Failure.invalidReplacementTitle }
            return self
        }

        /// Inserts into a body or a parent section. Indices refer to the current draft.
        ///
        /// - Parameters:
        ///   - section: FictionBook section to add or location of the containing section.
        ///   - container: Body or parent section that will contain the inserted section.
        ///   - index: Zero-based position in the relevant ordered collection.
        @discardableResult
        public func insertSection(
            _ section: Section,
            in container: SectionLocation = .init(bodyIndex: 0, sectionIndices: []),
            at index: Int? = nil
        ) throws -> Self {
            let parent = try element(at: container)
            if parent.isFB2(.section), parent.fb2Children.contains(where: Self.isTextBlock) {
                throw Failure.sectionContainsBlocks(container)
            }
            let children = parent.all(.section)
            let index = index ?? children.count
            guard (0...children.count).contains(index) else { throw Failure.invalidSectionIndex(index) }
            let authored = try author(section)
            try parent.insertChild(authored.section, before: children.indices.contains(index) ? children[index] : nil)
            try insert(authored.additions)
            return self
        }

        /// - Parameters:
        ///   - location: Location of the section in the FictionBook body.
        ///   - section: FictionBook section to add or location of the containing section.
        @discardableResult
        public func replaceSection(at location: SectionLocation, with section: Section) throws -> Self {
            let (parent, child) = try parentAndSection(at: location)
            let authored = try author(section, replacing: child)
            try parent.replaceChild(child, with: authored.section)
            try insert(authored.additions)
            return self
        }

        /// - Parameters:
        ///   - location: Location of the section in the FictionBook body.
        @discardableResult
        public func removeSection(at location: SectionLocation) throws -> Self {
            let (parent, child) = try parentAndSection(at: location)
            try parent.removeChild(child)
            if parent.isFB2(.body), !bodiesWithRemovedSections.contains(where: { $0 == parent }) {
                bodiesWithRemovedSections.append(parent)
            }
            return self
        }

        fileprivate func finalizedDocument() throws -> PublicationXML {
            for body in bodiesWithRemovedSections where body.all(.section).isEmpty {
                guard body != document.root.first(.body) else { throw CreationError.missingField("sections") }
                try document.root.removeChild(body)
            }
            // The caller can retain the editor after the batch. Isolate the returned book.
            return try document.cloned()
        }

        /// Moves a section within its parent. The index refers to its position after the move.
        ///
        /// - Parameters:
        ///   - location: Location of the section in the FictionBook body.
        ///   - index: Zero-based position in the relevant ordered collection.
        @discardableResult
        public func moveSection(at location: SectionLocation, to index: Int) throws -> Self {
            let (parent, child) = try parentAndSection(at: location)
            let siblings = parent.all(.section)
            guard siblings.indices.contains(index) else { throw Failure.invalidSectionIndex(index) }
            guard siblings[index] != child else { return self }
            let remaining = siblings.filter { $0 != child }
            try parent.removeChild(child)
            try parent.insertChild(child, before: remaining.indices.contains(index) ? remaining[index] : nil)
            return self
        }

        /// Updates a section heading while retaining its blocks, descendants, and attributes.
        ///
        /// - Parameters:
        ///   - location: Location of the section in the FictionBook body.
        ///   - title: Title of the publication or content item.
        @discardableResult
        public func renameSection(at location: SectionLocation, to title: String) throws -> Self {
            let (_, child) = try parentAndSection(at: location)
            let replacement = try Self.element("<title><p>\(PublicationXML.escape(title))</p></title>")
            if let original = child.first(.title) {
                try child.replaceChild(original, with: replacement)
            } else {
                try child.insertChild(replacement, before: child.elements.first)
            }
            return self
        }

        private func element(at location: SectionLocation) throws -> PublicationXML.Element {
            let bodies = document.root.all(.body)
            guard bodies.indices.contains(location.bodyIndex) else { throw Failure.invalidSectionContainer(location) }
            var element = bodies[location.bodyIndex]
            for index in location.sectionIndices {
                let children = element.all(.section)
                guard children.indices.contains(index) else { throw FB2.Failure.unknownSection(location) }
                element = children[index]
            }
            return element
        }

        private func parentAndSection(
            at location: SectionLocation
        ) throws -> (PublicationXML.Element, PublicationXML.Element) {
            guard let index = location.sectionIndices.last else { throw FB2.Failure.unknownSection(location) }
            let parent = try element(
                at: .init(bodyIndex: location.bodyIndex, sectionIndices: Array(location.sectionIndices.dropLast()))
            )
            let children = parent.all(.section)
            guard children.indices.contains(index) else { throw FB2.Failure.unknownSection(location) }
            return (parent, children[index])
        }

        private static func isTextBlock(_ element: PublicationXML.Element) -> Bool {
            [.p, .poem, .subtitle, .cite, .emptyLine, .table].contains(element.tag)
        }

        private typealias Additions = (
            footnotes: [PublicationXML.Element], endnotes: [PublicationXML.Element], binaries: [PublicationXML.Element]
        )

        private func author(
            _ section: Section,
            replacing old: PublicationXML.Element? = nil
        ) throws -> (section: PublicationXML.Element, additions: Additions) {
            let reserved = Self.identifiers(in: document.root, excluding: old)
            var writer = FB2ContentWriter(
                bodies: [Body(sections: [section])],
                description: .init(titleInfo: nil, documentInfo: nil),
                attachments: [],
                reservedIDs: Self.identifiers(in: document.root)
            )
            let element = try Self.element(writer.section(section))
            let additions = try Self.additions(from: &writer)
            try Self.validateIDs(writer.identifiers, against: reserved)
            return (element, additions)
        }

        private static func additions(from writer: inout FB2ContentWriter) throws -> Additions {
            func sections(_ markup: String) throws -> [PublicationXML.Element] {
                markup.isEmpty ? [] : try element("<body>\(markup)</body>").all(.section)
            }
            let footnotes = try sections(writer.automaticNotes())
            let endnotes = try sections(writer.automaticNotes(kind: .endnote))
            return (footnotes, endnotes, try writer.binaries.map { try element($0) })
        }

        private func insert(_ additions: Additions) throws {
            let footnotes = additions.footnotes
            if !footnotes.isEmpty || !additions.endnotes.isEmpty {
                let root = document.root
                let body = try root.all(.body).first { $0.attributes[.name] == "notes" }
                    ?? root.insertChild(Self.element("<body name=\"notes\"/>"), before: root.first(.binary))
                let existing = body.all(.section)
                let grouped = existing.count == 2 && existing[1].first(.section) != nil
                if !additions.endnotes.isEmpty && !grouped {
                    let first = try body.insertChild(Self.element("<section/>"))
                    for section in existing {
                        try first.insertChild(section)
                        try body.removeChild(section)
                    }
                    if existing.isEmpty && footnotes.isEmpty { try first.insertChild(Self.element("<empty-line/>")) }
                    try body.insertChild(Self.element("<section/>"))
                }
                let groups = body.all(.section)
                let first = grouped || !additions.endnotes.isEmpty ? groups[0] : body
                if !footnotes.isEmpty, first != body, first.elements.count == 1,
                    let placeholder = first.first(.emptyLine)
                {
                    try first.removeChild(placeholder)
                }
                for section in footnotes { try first.insertChild(section) }
                for section in additions.endnotes { try groups[1].insertChild(section) }
            }
            for binary in additions.binaries { try document.root.insertChild(binary) }
        }

        private static func identifiers(
            in element: PublicationXML.Element,
            excluding excluded: PublicationXML.Element? = nil
        ) -> Set<String> {
            var ids: Set<String> = []
            func collect(_ element: PublicationXML.Element) {
                guard element != excluded else { return }
                for name in MarkupAttribute.identifiers {
                    if let id = element.attributes[name] { ids.insert(id) }
                }
                for child in element.elements { collect(child) }
            }
            collect(element)
            return ids
        }

        private static func validateIDs(_ ids: Set<String>, against reserved: Set<String>) throws {
            if let id = ids.intersection(reserved).sorted().first { throw CreationError.duplicateContentIdentifier(id) }
        }

        private static func element(_ markup: String) throws -> PublicationXML.Element {
            let document = try PublicationXML(
                data: Data(
                    "<FictionBook xmlns=\"\(XMLNamespace.fictionBook)\" xmlns:xlink=\"\(XMLNamespace.xlink)\">\(markup)</FictionBook>"
                        .utf8
                )
            )
            guard let child = document.root.elements.first else { throw Failure.invalidFragment }
            return child
        }

        private static func updateMetadata(
            in target: PublicationXML.Element,
            before: PublicationXML.Element,
            after: PublicationXML.Element
        ) throws {
            let names = (before.elements + after.elements).map(\.localName)
            var visited: Set<String> = []
            for name in names where visited.insert(name).inserted {
                let previous = before.all(name)
                let replacement = after.all(name)
                guard !previous.elementsEqual(replacement, by: { $0.hasSameMarkup(as: $1) }) else {
                    continue
                }
                let original = target.all(name)
                // Keep the original containers and the fields the caller did not touch.
                if ["title-info", "src-title-info", "document-info", "publish-info"].contains(name),
                    let old = previous.first, let new = replacement.first, let current = original.first
                {
                    try updateMetadata(in: current, before: old, after: new)
                    continue
                }

                let sharedPrefix = zip(previous, replacement).prefix {
                    $0.hasSameMarkup(as: $1)
                }.count
                let sharedSuffix = zip(
                    previous.dropFirst(sharedPrefix).reversed(),
                    replacement.dropFirst(sharedPrefix).reversed()
                )
                .prefix { $0.hasSameMarkup(as: $1) }.count
                let nextNames = after.elements.drop(while: { !$0.isFB2(name) }).drop(while: { $0.isFB2(name) })
                    .map(\.localName)
                let rangeEnd = max(sharedPrefix, original.count - sharedSuffix)
                let next =
                    original.dropFirst(rangeEnd).first
                    ?? target.elements.first { candidate in
                        nextNames.contains { candidate.isFB2($0) }
                    }
                let removed = Array(original.dropFirst(sharedPrefix).prefix(rangeEnd - sharedPrefix))
                let inserted = Array(replacement.dropFirst(sharedPrefix).dropLast(sharedSuffix))
                for (index, pair) in zip(removed, inserted).enumerated() {
                    let (old, new) = pair
                    let position = sharedPrefix + index
                    if previous.indices.contains(position),
                        previous[position].hasSameMarkup(as: new)
                    {
                        continue
                    }
                    try target.replaceChild(old, with: new)
                }
                for old in removed.dropFirst(inserted.count) { try target.removeChild(old) }
                for new in inserted.dropFirst(removed.count) {
                    try target.insertChild(new, before: next)
                }
            }
        }
    }
}

extension FB2.Editor {
    func reserveIDs(in assets: BookAssets) {
        for id in Self.identifiers(in: document.root) { assets.reserve(id) }
    }

    func install(_ assets: BookAssets) throws {
        var writer = FB2ContentWriter()
        for item in assets.additions {
            try writer.attachment(.init(id: item.id, mediaType: item.type, data: item.data))
        }
        for binary in writer.binaries { try document.root.insertChild(Self.element(binary)) }
    }

    func appendImage(_ block: FB2.Section.Block, in id: String) throws {
        guard let section = document.root.path(to: { $0.isFB2(.section) && $0.matchesID(id) })?.last else {
            throw BookAssetError.invalidChapter(id)
        }
        var writer = FB2ContentWriter()
        let paragraph = try writer.block(block)
        let markup = section.first(.section) == nil ? paragraph : "<section>\(paragraph)</section>"
        try section.insertChild(Self.element(markup))
    }

    func installCSS(_ css: String) throws {
        guard !document.root.all(.stylesheet).contains(where: { $0.text == css && $0.attributes["type"] == "text/css" })
        else { return }
        let markup = try RichTextXML.element(
            .stylesheet,
            attributes: ["type": "text/css"],
            content: PublicationXML.escape(css)
        )
        try document.root.insertChild(Self.element(markup), before: document.root.first("description"))
    }
}
