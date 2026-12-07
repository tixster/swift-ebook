public import EBOOKCore

extension FB2 {
    public struct LocalizedText: Equatable, Sendable {
        public var value: String
        public var language: String?

        public var languageTag: LanguageTag? {
            get { language.map(LanguageTag.init(rawValue:)) }
            set { language = newValue?.rawValue }
        }

        public init(_ value: String, language: LanguageTag) {
            self.init(value, language: language.rawValue)
        }

        public init(_ value: String, language: String? = nil) {
            self.value = value
            self.language = language
        }
    }

    public struct Genre: Equatable, Sendable {
        public var code: String
        /// The optional XML Schema integer percentage.
        public var match: String?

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

        public init(name: String, number: String? = nil, language: String? = nil, children: [Series] = []) {
            self.name = name
            self.number = number
            self.language = language
            self.children = children
        }

        public init(name: String, number: Int, language: String? = nil, children: [Series] = []) {
            self.init(name: name, number: String(number), language: language, children: children)
        }
    }

    public struct Annotation: Equatable, Sendable {
        public var id: String?
        public var language: String?
        public var blocks: [Section.Block]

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

        public init(type: String, text: LocalizedText) {
            self.type = type
            self.text = text
        }

        /// Stores an illustrator credit using the library's FB2 custom metadata convention.
        public static func illustrator(_ name: String, language: String? = nil) -> Self {
            .init(type: illustratorType, text: .init(name, language: language))
        }
    }

    public struct Output: Equatable, Sendable {
        public enum Mode: String, Sendable { case free, paid }
        public enum Instruction: String, Sendable { case allow, deny, require }

        public struct Part: Equatable, Sendable {
            public var href: String
            public var include: Instruction
            public var linkType: String?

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

            public init(name: String, create: Instruction? = nil, price: String? = nil, parts: [Part] = []) {
                self.name = name
                self.create = create
                self.price = price
                self.parts = parts
            }
        }

        public enum Rule: Equatable, Sendable {
            case part(Part)
            case documentClass(DocumentClass)
        }

        public var mode: Mode
        public var includeAll: Instruction
        public var price: String?
        public var currency: String?
        public var rules: [Rule]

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

        public init(_ text: String, value: String? = nil, language: String? = nil) {
            self.text = text
            self.value = value
            self.language = language
        }
    }
}

extension FB2 {
    public struct Author: Equatable, Sendable {
        public enum NamePart: String, Sendable {
            case firstName = "first-name"
            case middleName = "middle-name"
            case lastName = "last-name"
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
