public import EBOOKCore

extension FB2 {
    public struct TextBody: Equatable, Sendable {
        public let name: String?
        public let title: [TextBlock]
        public let sections: [TextSection]
        public let formattedTitle: BlockTitle?
        public let language: String?
        public let epigraphs: [Epigraph]
        public let leadingImage: ImageReference?

        init(_ element: PublicationXML.Element, index: Int) {
            let namespace = FB2TextMarkup.namespace
            let title = element.first("title", in: namespace)
            self.name = element.attributes["name"]
            self.title = TextSection.paragraphs(in: title)
            self.formattedTitle = FB2BlockMarkup.title(title)
            self.language = element.attributes["xml:lang"]
            self.epigraphs = element.all("epigraph", in: namespace).map(FB2BlockMarkup.epigraph)
            self.leadingImage = element.fb2Children.first
                .flatMap { $0.localName == "image" ? FB2BlockMarkup.imageReference($0) : nil }
            self.sections = element.all("section", in: namespace).enumerated().map { childIndex, child in
                TextSection(child, location: SectionLocation(bodyIndex: index, sectionIndices: [childIndex]))
            }
        }
    }

    /// A section's position in one FB2 book, including sections without an XML ID.
    public struct SectionLocation: Equatable, Sendable {
        /// Zero-based index of the containing body.
        public let bodyIndex: Int
        /// Zero-based child-section indices from the body to the section.
        public let sectionIndices: [Int]

        /// Creates a `SectionLocation` value.
        ///
        /// - Parameters:
        ///   - bodyIndex: Zero-based index of the containing body.
        ///   - sectionIndices: Zero-based indices from the body through nested sections.
        public init(bodyIndex: Int, sectionIndices: [Int]) {
            self.bodyIndex = bodyIndex
            self.sectionIndices = sectionIndices
        }

        func appending(_ index: Int) -> Self {
            Self(bodyIndex: bodyIndex, sectionIndices: sectionIndices + [index])
        }
    }

    public struct TextSection: Equatable, Sendable {
        public let id: String?
        public let location: SectionLocation
        public let title: [TextBlock]
        /// The section's blocks in document order, including the leading image if present.
        public let blocks: [Section.Block]
        public let paragraphs: [TextBlock]
        public let sections: [TextSection]
        public let formattedTitle: BlockTitle?
        public let language: String?
        public let epigraphs: [Epigraph]
        public let leadingImage: ImageReference?
        public let annotation: Annotation?
        /// Content blocks without the leading image. Use these with `Section.leadingImage` when creating a section.
        public var contentBlocks: [Section.Block] { leadingImage == nil ? blocks : Array(blocks.dropFirst()) }

        init(_ element: PublicationXML.Element, location: SectionLocation) {
            let namespace = FB2TextMarkup.namespace
            let title = element.first("title", in: namespace)
            self.id = element.attributes["id"]
            self.location = location
            self.title = Self.paragraphs(in: title)
            self.formattedTitle = FB2BlockMarkup.title(title)
            self.language = element.attributes["xml:lang"]
            self.epigraphs = element.all("epigraph", in: namespace).map(FB2BlockMarkup.epigraph)
            self.leadingImage = element.fb2Children.drop(while: {
                $0.localName == "title" || $0.localName == "epigraph"
            }).first
                .flatMap { $0.localName == "image" ? FB2BlockMarkup.imageReference($0) : nil }
            self.annotation = element.first("annotation", in: namespace).map(FB2MetadataMarkup.annotation)
            self.blocks = FB2BlockMarkup.sectionBlocks(in: element).compactMap(FB2BlockMarkup.sectionBlock)
            self.paragraphs = Self.paragraphs(in: element)
            self.sections = element.all("section", in: namespace).enumerated().map { index, child in
                Self(child, location: location.appending(index))
            }
        }

        static func paragraphs(in element: PublicationXML.Element?) -> [TextBlock] {
            element?.all("p", in: FB2TextMarkup.namespace).map {
                TextBlock(content: FB2TextMarkup.read($0), attributes: $0.attributes)
            } ?? []
        }

    }
}
