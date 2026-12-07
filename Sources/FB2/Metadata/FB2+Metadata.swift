public import EBOOKCore

extension FB2 {
    public struct LocalizedText: Equatable, Sendable {
        public var value: String
        public var language: String?

        public var languageTag: LanguageTag? {
            get { language.map(LanguageTag.init(rawValue:)) }
            set { language = newValue?.rawValue }
        }

        /// Creates a `LocalizedText` value.
        ///
        /// - Parameters:
        ///   - value: Value to encode or store.
        ///   - language: Language tag for the publication or content.
        public init(_ value: String, language: LanguageTag) {
            self.init(value, language: language.rawValue)
        }

        /// Creates a `LocalizedText` value.
        ///
        /// - Parameters:
        ///   - value: Value to encode or store.
        ///   - language: Language tag for the publication or content.
        public init(_ value: String, language: String? = nil) {
            self.value = value
            self.language = language
        }
    }

    public struct Genre: Equatable, Sendable {
        public var code: String
        /// The optional XML Schema integer percentage.
        public var match: String?

        /// Creates a `Genre` value.
        ///
        /// - Parameters:
        ///   - code: Vocabulary code to store.
        ///   - match: Optional percentage indicating how closely the book matches the genre.
        public init(_ code: String, match: String? = nil) {
            self.code = code
            self.match = match
        }
    }

    public struct Series: Equatable, Sendable {
        public var name: String
        /// The FB2 sequence number, stored as an XML Schema integer.
        public var number: String?
        public var language: String?
        public var children: [Series]

        /// Creates a `Series` value.
        ///
        /// - Parameters:
        ///   - name: Name of the element, metadata term, or contributor.
        ///   - number: Position of the publication in the series.
        ///   - language: Language tag for the publication or content.
        ///   - children: Nested elements or entries in document order.
        public init(name: String, number: String? = nil, language: String? = nil, children: [Series] = []) {
            self.name = name
            self.number = number
            self.language = language
            self.children = children
        }

        /// Creates a `Series` value.
        ///
        /// - Parameters:
        ///   - name: Name of the element, metadata term, or contributor.
        ///   - number: Position of the publication in the series.
        ///   - language: Language tag for the publication or content.
        ///   - children: Nested elements or entries in document order.
        public init(name: String, number: Int, language: String? = nil, children: [Series] = []) {
            self.init(name: name, number: String(number), language: language, children: children)
        }
    }

    public struct Annotation: Equatable, Sendable {
        public var id: String?
        public var language: String?
        public var blocks: [Section.Block]

        /// Creates a `Annotation` value.
        ///
        /// - Parameters:
        ///   - blocks: Content blocks in reading order.
        ///   - id: Identifier used to address this item.
        ///   - language: Language tag for the publication or content.
        public init(blocks: [Section.Block], id: String? = nil, language: String? = nil) {
            self.id = id
            self.language = language
            self.blocks = blocks
        }
    }

    public struct TitleInfo: Equatable, Sendable {
        public var title: LocalizedText?
        public var language: String?
        public var languageTag: LanguageTag? {
            get { language.map(LanguageTag.init(rawValue:)) }
            set { language = newValue?.rawValue }
        }

        public var sourceLanguageTag: LanguageTag? {
            get { sourceLanguage.map(LanguageTag.init(rawValue:)) }
            set { sourceLanguage = newValue?.rawValue }
        }

        public var authors: [Author]
        public var genres: [Genre]
        public var annotation: Annotation?
        public var keywords: LocalizedText?
        public var date: DateValue?
        public var coverImages: [ImageReference]
        public var sourceLanguage: String?
        public var translators: [Author]
        public var series: [Series]

        /// Creates a `TitleInfo` value.
        ///
        /// - Parameters:
        ///   - title: Title of the publication or content item.
        ///   - language: Language tag for the publication or content.
        ///   - authors: Publication or section authors in display order.
        ///   - genres: FictionBook genre classifications.
        ///   - annotation: Descriptive text attached to the book or section.
        ///   - keywords: Search keywords recorded in the title information.
        ///   - date: Date recorded for the title, document, or poem.
        ///   - coverImages: References to images displayed on the FictionBook cover.
        ///   - sourceLanguage: Language of the original work.
        ///   - translators: Translators in display order.
        ///   - series: Series memberships and positions.
        public init(
            title: LocalizedText?,
            language: String?,
            authors: [Author],
            genres: [Genre] = [.init("unrecognised")],
            annotation: Annotation? = nil,
            keywords: LocalizedText? = nil,
            date: DateValue? = nil,
            coverImages: [ImageReference] = [],
            sourceLanguage: String? = nil,
            translators: [Author] = [],
            series: [Series] = []
        ) {
            self.title = title
            self.language = language
            self.authors = authors
            self.genres = genres
            self.annotation = annotation
            self.keywords = keywords
            self.date = date
            self.coverImages = coverImages
            self.sourceLanguage = sourceLanguage
            self.translators = translators
            self.series = series
        }
    }

    public struct DocumentInfo: Equatable, Sendable {
        public var authors: [Author]
        public var date: DateValue?
        public var identifier: String?
        public var publicationIdentifier: PublicationIdentifier? {
            get { identifier.map(PublicationIdentifier.init(rawValue:)) }
            set { identifier = newValue?.rawValue }
        }

        /// The XML Schema float used in the document, including its original precision.
        public var version: String?
        public var program: LocalizedText?
        public var sourceURLs: [String]
        public var sourceOCR: LocalizedText?
        public var history: Annotation?
        public var publishers: [Author]

        /// Creates a `DocumentInfo` value.
        ///
        /// - Parameters:
        ///   - authors: Publication or section authors in display order.
        ///   - date: Date recorded for the title, document, or poem.
        ///   - identifier: Publication identifier to store in the package or document metadata.
        ///   - version: FictionBook document revision, stored using its original XML numeric spelling.
        ///   - program: Program used to create the FictionBook document.
        ///   - sourceURLs: URLs of the source materials.
        ///   - sourceOCR: Source attribution for the OCR text.
        ///   - history: Revision history recorded with the document metadata.
        ///   - publishers: Publishers recorded in the FictionBook document information.
        public init(
            authors: [Author],
            date: DateValue?,
            identifier: String?,
            version: String? = "1.0",
            program: LocalizedText? = nil,
            sourceURLs: [String] = [],
            sourceOCR: LocalizedText? = nil,
            history: Annotation? = nil,
            publishers: [Author] = []
        ) {
            self.authors = authors
            self.date = date
            self.identifier = identifier
            self.version = version
            self.program = program
            self.sourceURLs = sourceURLs
            self.sourceOCR = sourceOCR
            self.history = history
            self.publishers = publishers
        }
    }

    public struct PublishInfo: Equatable, Sendable {
        public var bookName: LocalizedText?
        public var publisher: LocalizedText?
        public var city: LocalizedText?
        /// The XML Schema year with its optional time zone.
        public var year: String?
        public var isbn: LocalizedText?
        public var series: [Series]

        /// Creates a `PublishInfo` value.
        ///
        /// - Parameters:
        ///   - bookName: Title used in the publication imprint.
        ///   - publisher: Publisher recorded in the publication imprint.
        ///   - city: City recorded in the publication imprint.
        ///   - year: Year recorded in the publication imprint.
        ///   - isbn: ISBN recorded in the FictionBook publication imprint.
        ///   - series: Series memberships and positions.
        public init(
            bookName: LocalizedText? = nil,
            publisher: LocalizedText? = nil,
            city: LocalizedText? = nil,
            year: String? = nil,
            isbn: LocalizedText? = nil,
            series: [Series] = []
        ) {
            self.bookName = bookName
            self.publisher = publisher
            self.city = city
            self.year = year
            self.isbn = isbn
            self.series = series
        }
    }

    public struct CustomInfo: Equatable, Sendable {
        public static let illustratorType = "illustrator"
        public var type: String
        public var text: LocalizedText

        /// Creates a `CustomInfo` value.
        ///
        /// - Parameters:
        ///   - type: Vocabulary term describing the entry’s type.
        ///   - text: Text or textual reference carried by the element.
        public init(type: String, text: LocalizedText) {
            self.type = type
            self.text = text
        }

        /// Stores an illustrator credit using the library's FB2 custom metadata convention.
        ///
        /// - Parameters:
        ///   - name: Name of the element, metadata term, or contributor.
        ///   - language: Language tag for the publication or content.
        public static func illustrator(_ name: String, language: String? = nil) -> Self {
            .init(type: illustratorType, text: .init(name, language: language))
        }
    }

    public struct Output: Equatable, Sendable {
        /// Distribution mode declared by a FictionBook output instruction.
        public enum Mode: String, Sendable {
            /// The output mode describes free distribution.
            case free
            /// The output mode describes paid distribution.
            case paid
        }
        /// Permission or requirement declared by a FictionBook output rule.
        public enum Instruction: String, Sendable {
            /// The output instruction permits the operation.
            case allow
            /// The output instruction prohibits the operation.
            case deny
            /// The output instruction requires the operation.
            case require
        }

        public struct Part: Equatable, Sendable {
            public var href: String
            public var include: Instruction
            public var linkType: String?

            /// Creates a `Part` value.
            ///
            /// - Parameters:
            ///   - href: Link target, resolved relative to the containing document when relative.
            ///   - include: Whether the matching part is included in the output.
            ///   - linkType: Link type recorded in the FictionBook XML.
            public init(href: String, include: Instruction, linkType: String? = nil) {
                self.href = href
                self.include = include
                self.linkType = linkType
            }
        }

        public struct DocumentClass: Equatable, Sendable {
            public var name: String
            public var create: Instruction?
            public var price: String?
            public var parts: [Part]

            /// Creates a `DocumentClass` value.
            ///
            /// - Parameters:
            ///   - name: Name of the element, metadata term, or contributor.
            ///   - create: Whether the matching document class may be created.
            ///   - price: Price specified by the FictionBook output instruction.
            ///   - parts: Ordered structural components of the value.
            public init(name: String, create: Instruction? = nil, price: String? = nil, parts: [Part] = []) {
                self.name = name
                self.create = create
                self.price = price
                self.parts = parts
            }
        }

        /// A rule governing FictionBook output.
        public enum Rule: Equatable, Sendable {
            /// An output rule that applies to a specific part.
            case part(Part)
            /// An output rule that applies to a document class.
            case documentClass(DocumentClass)
        }

        public var mode: Mode
        public var includeAll: Instruction
        public var price: String?
        public var currency: String?
        public var rules: [Rule]

        /// Creates a `Output` value.
        ///
        /// - Parameters:
        ///   - mode: Reading or validation mode to apply to the operation.
        ///   - includeAll: Whether output includes parts that have no explicit inclusion rule.
        ///   - price: Price specified by the FictionBook output instruction.
        ///   - currency: Currency used for the output price.
        ///   - rules: Rules that control FictionBook output.
        public init(
            mode: Mode,
            includeAll: Instruction,
            price: String? = nil,
            currency: String? = nil,
            rules: [Rule] = []
        ) {
            self.mode = mode
            self.includeAll = includeAll
            self.price = price
            self.currency = currency
            self.rules = rules
        }
    }

    public struct Description: Equatable, Sendable {
        public var titleInfo: TitleInfo?
        public var sourceTitleInfo: TitleInfo?
        public var documentInfo: DocumentInfo?
        public var publishInfo: PublishInfo?
        public var customInfo: [CustomInfo]
        public var outputs: [Output]

        /// Creates a `Description` value.
        ///
        /// - Parameters:
        ///   - titleInfo: Title and bibliographic metadata for the work.
        ///   - sourceTitleInfo: Title metadata for the original work.
        ///   - documentInfo: Metadata about the FictionBook document and its creation.
        ///   - publishInfo: Publication imprint and edition metadata.
        ///   - customInfo: Custom FictionBook information fields.
        ///   - outputs: FictionBook output instructions.
        public init(
            titleInfo: TitleInfo?,
            sourceTitleInfo: TitleInfo? = nil,
            documentInfo: DocumentInfo?,
            publishInfo: PublishInfo? = nil,
            customInfo: [CustomInfo] = [],
            outputs: [Output] = []
        ) {
            self.titleInfo = titleInfo
            self.sourceTitleInfo = sourceTitleInfo
            self.documentInfo = documentInfo
            self.publishInfo = publishInfo
            self.customInfo = customInfo
            self.outputs = outputs
        }
    }

    public struct DateValue: Equatable, Sendable {
        public var text: String
        /// The optional XML Schema date with its optional time zone.
        public var value: String?
        public var language: String?

        /// Creates a `DateValue` value.
        ///
        /// - Parameters:
        ///   - text: Text or textual reference carried by the element.
        ///   - value: Value to encode or store.
        ///   - language: Language tag for the publication or content.
        public init(_ text: String, value: String? = nil, language: String? = nil) {
            self.text = text
            self.value = value
            self.language = language
        }
    }
}

extension FB2 {
    public struct Author: Equatable, Sendable {
        /// A named field in a FictionBook author’s name.
        public enum NamePart: String, Sendable {
            /// The author’s given name.
            case firstName = "first-name"
            /// The author’s middle name.
            case middleName = "middle-name"
            /// The author’s family name.
            case lastName = "last-name"
            /// The author’s nickname or pen name.
            case nickname
        }

        public let firstName: String?
        public let middleName: String?
        public let lastName: String?
        public let nickname: String?

        public let homePages: [String]
        public let emails: [String]
        public let id: String?
        public let nameLanguages: [NamePart: String]

        /// Creates a `Author` value.
        ///
        /// - Parameters:
        ///   - firstName: Given name of the author.
        ///   - lastName: Family name of the author.
        ///   - middleName: Middle name of the author.
        ///   - nickname: Nickname or pen name.
        ///   - homePages: Author website addresses.
        ///   - emails: Email addresses associated with the author.
        ///   - id: Identifier used to address this item.
        ///   - nameLanguages: Language information associated with the author’s name fields.
        public init(
            firstName: String,
            lastName: String,
            middleName: String? = nil,
            nickname: String? = nil,
            homePages: [String] = [],
            emails: [String] = [],
            id: String? = nil,
            nameLanguages: [NamePart: String] = [:]
        ) {
            self.init(
                components: (firstName, middleName, lastName, nickname),
                homePages: homePages,
                emails: emails,
                id: id,
                nameLanguages: nameLanguages
            )
        }

        /// Creates a `Author` value.
        ///
        /// - Parameters:
        ///   - nickname: Nickname or pen name.
        ///   - homePages: Author website addresses.
        ///   - emails: Email addresses associated with the author.
        ///   - id: Identifier used to address this item.
        ///   - nameLanguages: Language information associated with the author’s name fields.
        public init(
            nickname: String,
            homePages: [String] = [],
            emails: [String] = [],
            id: String? = nil,
            nameLanguages: [NamePart: String] = [:]
        ) {
            self.init(
                components: (nil, nil, nil, nickname),
                homePages: homePages,
                emails: emails,
                id: id,
                nameLanguages: nameLanguages
            )
        }

        init(
            components: (first: String?, middle: String?, last: String?, nickname: String?),
            homePages: [String],
            emails: [String],
            id: String?,
            nameLanguages: [NamePart: String]
        ) {
            self.firstName = components.first
            self.middleName = components.middle
            self.lastName = components.last
            self.nickname = components.nickname
            self.homePages = homePages
            self.emails = emails
            self.id = id
            self.nameLanguages = nameLanguages
        }
    }
}
