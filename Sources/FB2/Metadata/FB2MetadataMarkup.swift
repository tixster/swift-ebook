import EBOOKCore
import Foundation

enum FB2MetadataMarkup {
    typealias Element = PublicationXML.Element
    typealias LocalizedText = FB2.LocalizedText
    typealias Author = FB2.Author
    typealias Series = FB2.Series
    typealias Output = FB2.Output
    private static let namespace = FB2TextMarkup.namespace

    static func read(_ element: Element) -> FB2.Description {
        let publication = first("publish-info", in: element).map { info in
            FB2.PublishInfo(
                bookName: first("book-name", in: info).map(localized),
                publisher: first("publisher", in: info).map(localized),
                city: first("city", in: info).map(localized),
                year: first("year", in: info)?.text,
                isbn: first("isbn", in: info).map(localized),
                series: all("sequence", in: info).compactMap(series)
            )
        }
        return .init(
            titleInfo: first("title-info", in: element).map(titleInfo),
            sourceTitleInfo: first("src-title-info", in: element).map(titleInfo),
            documentInfo: first("document-info", in: element).map(documentInfo),
            publishInfo: publication,
            customInfo: all("custom-info", in: element).compactMap { info in
                info.attributes[.infoType].map { .init(type: $0, text: localized(info)) }
            },
            outputs: all("output", in: element).compactMap(output)
        )
    }

    static func author(_ element: Element) -> Author {
        var nameLanguages: [Author.NamePart: String] = [:]
        for part in [Author.NamePart.firstName, .middleName, .lastName, .nickname] {
            nameLanguages[part] = first(part.rawValue, in: element)?.attributes[.xmlLang]
        }
        return Author(
            components: (
                first("first-name", in: element)?.text, first("middle-name", in: element)?.text,
                first("last-name", in: element)?.text, first("nickname", in: element)?.text
            ),
            homePages: all("home-page", in: element).map(\.text),
            emails: all("email", in: element).map(\.text),
            id: first("id", in: element)?.text,
            nameLanguages: nameLanguages
        )
    }

    static func series(_ element: Element) -> Series? {
        guard let name = element.attributes[.name] else { return nil }
        return Series(
            name: name,
            number: element.attributes[.number],
            language: element.attributes[.xmlLang],
            children: all("sequence", in: element).compactMap(series)
        )
    }

    private static func titleInfo(_ element: Element) -> FB2.TitleInfo {
        let cover = first("coverpage", in: element).map { all("image", in: $0) } ?? []
        return .init(
            title: first("book-title", in: element).map(localized),
            language: first("lang", in: element)?.text,
            authors: all("author", in: element).map(author),
            genres: all("genre", in: element).map { .init($0.text, match: $0.attributes["match"]) },
            annotation: first("annotation", in: element).map(annotation),
            keywords: first("keywords", in: element).map(localized),
            date: first("date", in: element).map(date),
            coverImages: cover.compactMap { image in
                guard case let .imageReference(reference) = FB2BlockMarkup.sectionBlock(image) else { return nil }
                return reference
            },
            sourceLanguage: first("src-lang", in: element)?.text,
            translators: all("translator", in: element).map(author),
            series: all("sequence", in: element).compactMap(series)
        )
    }

    private static func documentInfo(_ element: Element) -> FB2.DocumentInfo {
        .init(
            authors: all("author", in: element).map(author),
            date: first("date", in: element).map(date),
            identifier: first("id", in: element)?.text,
            version: first("version", in: element)?.text,
            program: first("program-used", in: element).map(localized),
            sourceURLs: all("src-url", in: element).map(\.text),
            sourceOCR: first("src-ocr", in: element).map(localized),
            history: first("history", in: element).map(annotation),
            publishers: all("publisher", in: element).map(author)
        )
    }

    private static func output(_ element: Element) -> Output? {
        guard let mode = element.attributes["mode"].flatMap(Output.Mode.init(rawValue:)),
            let include = element.attributes["include-all"].flatMap(Output.Instruction.init(rawValue:))
        else { return nil }
        let rules: [Output.Rule] = element.fb2Children.compactMap { child in
            if child.localName == "part" { return part(child).map(Output.Rule.part) }
            guard child.localName == "output-document-class", let name = child.attributes[.name] else { return nil }
            return .documentClass(
                .init(
                    name: name,
                    create: child.attributes["create"].flatMap(Output.Instruction.init(rawValue:)),
                    price: child.attributes["price"],
                    parts: all("part", in: child).compactMap(part)
                )
            )
        }
        return .init(
            mode: mode,
            includeAll: include,
            price: element.attributes["price"],
            currency: element.attributes["currency"],
            rules: rules
        )
    }

    private static func part(_ element: Element) -> Output.Part? {
        guard let href = element.attribute(.href, in: FB2TextMarkup.xlink),
            let include = element.attributes["include"].flatMap(Output.Instruction.init(rawValue:))
        else { return nil }
        return .init(href: href, include: include, linkType: element.attribute(.type, in: FB2TextMarkup.xlink))
    }

    static func annotation(_ element: Element) -> FB2.Annotation {
        .init(
            blocks: FB2BlockMarkup.sectionBlocks(in: element).compactMap(FB2BlockMarkup.sectionBlock),
            id: element.attributes[.id],
            language: element.attributes[.xmlLang]
        )
    }

    private static func date(_ element: Element) -> FB2.DateValue {
        .init(element.text, value: element.attributes[.value], language: element.attributes[.xmlLang])
    }

    private static func localized(_ element: Element) -> LocalizedText {
        .init(element.text, language: element.attributes[.xmlLang])
    }
    private static func first(_ name: String, in element: Element) -> Element? { element.first(name, in: namespace) }
    private static func all(_ name: String, in element: Element) -> [Element] { element.all(name, in: namespace) }

    static func writeAuthor(_ author: Author, as tag: String) throws -> String {
        let hasName = author.firstName != nil && author.lastName != nil
        let hasOnlyNickname =
            author.firstName == nil && author.lastName == nil && author.middleName == nil && author.nickname != nil
        guard hasName || hasOnlyNickname,
            [author.firstName, author.lastName, author.nickname].compactMap({ $0 })
                .contains(where: { $0.contains(where: { !$0.isWhitespace }) })
        else { throw FB2.CreationError.invalidAuthor }
        let parts: [(Author.NamePart, String?)] = [
            (.firstName, author.firstName), (.middleName, author.middleName), (.lastName, author.lastName),
            (.nickname, author.nickname),
        ]
        var contents = try parts.map { part, value in
            try text(part.rawValue, value.map { .init($0, language: author.nameLanguages[part]) })
        }.joined()
        contents += author.homePages.map { string("home-page", $0) }.joined()
        contents += author.emails.map { string("email", $0) }.joined()
        contents += string("id", author.id)
        return try RichTextXML.element(tag, attributes: [:], content: contents)
    }

    static func write(
        _ value: FB2.Description,
        cover: FB2.Image?,
        writer: inout FB2ContentWriter,
        legacyGenres: Set<String> = []
    ) throws -> String {
        guard let info = value.titleInfo, let document = value.documentInfo else {
            throw FB2.CreationError.missingField("description")
        }
        let coverMarkup = try cover.map { try writer.image($0) } ?? ""
        var xml = try writeTitle(info, as: "title-info", cover: coverMarkup, writer: &writer, legacyGenres: legacyGenres)
        if let source = value.sourceTitleInfo {
            xml += try writeTitle(source, as: "src-title-info", cover: "", writer: &writer, legacyGenres: legacyGenres)
        }
        xml += try writeDocument(document, writer: &writer)
        if let publication = value.publishInfo {
            let name = try text("book-name", publication.bookName)
            let publisher = try text("publisher", publication.publisher)
            let city = try text("city", publication.city)
            let isbn = try text("isbn", publication.isbn)
            if let year = publication.year, !isYear(year) {
                throw FB2.CreationError.invalidMetadata("publish-info/year")
            }
            xml +=
                "<publish-info>" + name + publisher + city + string("year", publication.year)
                + isbn + (try publication.series.map(writeSeries).joined()) + "</publish-info>"
        }
        for info in value.customInfo {
            xml += try RichTextXML.element(
                "custom-info",
                attributes: ["info-type": info.type, MarkupAttribute.xmlLang.rawValue: info.text.language]
                    .compactMapValues { $0 },
                content: PublicationXML.escape(info.text.value)
            )
        }
        guard value.outputs.count <= 2 else { throw FB2.CreationError.invalidMetadata("outputs") }
        xml += try value.outputs.map(writeOutput).joined()
        return "<description>" + xml + "</description>"
    }

    private static func writeTitle(
        _ info: FB2.TitleInfo,
        as tag: String,
        cover: String,
        writer: inout FB2ContentWriter,
        legacyGenres: Set<String>
    ) throws -> String {
        guard let title = info.title, title.value.contains(where: { !$0.isWhitespace }),
            let language = info.language, language.contains(where: { !$0.isWhitespace }),
            !info.authors.isEmpty, !info.genres.isEmpty
        else { throw FB2.CreationError.missingField(tag) }
        var content = try info.genres.map { genre in
            guard FB2.authoringGenres.contains(genre.code) || legacyGenres.contains(genre.code) else {
                throw FB2.CreationError.unknownGenre(genre.code)
            }
            return try RichTextXML.element(
                "genre",
                attributes: ["match": try integer(genre.match, field: "genre/@match")]
                    .compactMapValues { $0 },
                content: PublicationXML.escape(genre.code)
            )
        }.joined()
        content += try info.authors.map { try writeAuthor($0, as: "author") }.joined()
        content += try text("book-title", title)
        content += try writeAnnotation(info.annotation, as: "annotation", writer: &writer)
        content += try text("keywords", info.keywords)
        content += try writeDate(info.date)
        let images =
            try info.coverImages.map { image in
                guard image.id == nil, image.title == nil else {
                    throw FB2.CreationError.invalidMetadata("coverpage/image")
                }
                return try writer.imageReference(image)
            }.joined() + cover
        if !images.isEmpty { content += "<coverpage>" + images + "</coverpage>" }
        content += string("lang", language) + string("src-lang", info.sourceLanguage)
        content += try info.translators.map { try writeAuthor($0, as: "translator") }.joined()
        content += try info.series.map(writeSeries).joined()
        return try RichTextXML.element(tag, attributes: [:], content: content)
    }

    private static func writeDocument(_ document: FB2.DocumentInfo, writer: inout FB2ContentWriter) throws -> String
    {
        guard !document.authors.isEmpty, let date = document.date, let id = document.identifier,
            id.contains(where: { !$0.isWhitespace }), let version = document.version
        else {
            throw FB2.CreationError.missingField("document-info")
        }
        var content = try document.authors.map { try writeAuthor($0, as: "author") }.joined()
        content += try text("program-used", document.program) + writeDate(date)
        content += document.sourceURLs.map { string("src-url", $0) }.joined()
        content += try text("src-ocr", document.sourceOCR)
        content += string("id", id) + string("version", try float(version, field: "document-info/version"))
        content += try writeAnnotation(document.history, as: "history", writer: &writer)
        content += try document.publishers.map { try writeAuthor($0, as: "publisher") }.joined()
        return "<document-info>" + content + "</document-info>"
    }

    static func writeAnnotation(
        _ value: FB2.Annotation?,
        as tag: String,
        writer: inout FB2ContentWriter
    ) throws -> String {
        guard let value else { return "" }
        try writer.registerIdentifier(value.id)
        let content = try value.blocks.map { block in
            if case .imageReference = block { throw FB2.CreationError.invalidMetadata(tag + "/image") }
            return try writer.block(block)
        }.joined()
        let attributes = [MarkupAttribute.id.rawValue: value.id, MarkupAttribute.xmlLang.rawValue: value.language].compactMapValues { $0 }
        return try RichTextXML.element(tag, attributes: attributes, content: content)
    }

    private static func writeSeries(_ series: Series) throws -> String {
        let number = try integer(series.number, field: "sequence/@number")
        let attributes = ["name": series.name, "number": number, MarkupAttribute.xmlLang.rawValue: series.language].compactMapValues { $0 }
        let children = try series.children.map(writeSeries).joined()
        return try RichTextXML.element("sequence", attributes: attributes, content: children.isEmpty ? nil : children)
    }

    private static func writeOutput(_ output: Output) throws -> String {
        let attributes = [
            "mode": output.mode.rawValue, "include-all": output.includeAll.rawValue, "currency": output.currency,
            "price": try float(output.price, field: "output/@price"),
        ].compactMapValues { $0 }
        let children = try output.rules.map { rule in
            switch rule {
            case let .part(part): return try writePart(part)
            case let .documentClass(group):
                let attributes = [
                    "name": group.name, "create": group.create?.rawValue,
                    "price": try float(group.price, field: "output-document-class/@price"),
                ].compactMapValues { $0 }
                return try RichTextXML.element(
                    "output-document-class",
                    attributes: attributes,
                    content: group.parts.map(writePart).joined()
                )
            }
        }.joined()
        return try RichTextXML.element("output", attributes: attributes, content: children)
    }

    private static func writePart(_ part: Output.Part) throws -> String {
        let attributes = [MarkupAttribute.xlinkHref.rawValue: part.href, "include": part.include.rawValue, MarkupAttribute.xlinkType.rawValue: part.linkType]
            .compactMapValues { $0 }
        return try RichTextXML.element("part", attributes: attributes, content: nil)
    }

    private static func writeDate(_ date: FB2.DateValue?) throws -> String {
        guard let date else { return "" }
        if let value = date.value, !FB2BlockValidation.isDate(value) {
            throw FB2.CreationError.invalidMetadata("date/@value")
        }
        return try RichTextXML.element(
            .date,
            attributes: ["value": date.value, MarkupAttribute.xmlLang.rawValue: date.language].compactMapValues { $0 },
            content: PublicationXML.escape(date.text)
        )
    }

    private static func text(_ name: String, _ value: LocalizedText?) throws -> String {
        guard let value else { return "" }
        return try RichTextXML.element(
            name,
            attributes: value.language.map { [MarkupAttribute.xmlLang.rawValue: $0] } ?? [:],
            content: PublicationXML.escape(value.value)
        )
    }

    private static func string(_ name: String, _ value: String?) -> String {
        value.map { "<\(name)>\(PublicationXML.escape($0))</\(name)>" } ?? ""
    }

    private static func integer(_ value: String?, field: String) throws -> String? {
        if let value, FB2.Table.Span(rawValue: value) == nil { throw FB2.CreationError.invalidMetadata(field) }
        return value
    }

    private static func float(_ value: String?, field: String) throws -> String? {
        if let value {
            let lexical = FB2BlockMarkup.trimXMLWhitespace(value)
            let allowed =
                lexical.range(
                    of: #"\A[+-]?(?:[0-9]+(?:\.[0-9]*)?|\.[0-9]+)(?:[Ee][+-]?[0-9]+)?\z"#,
                    options: .regularExpression
                ) != nil
            if !allowed && !["INF", "-INF", "NaN"].contains(lexical) {
                throw FB2.CreationError.invalidMetadata(field)
            }
        }
        return value
    }

    private static func isYear(_ value: String) -> Bool {
        let lexical = FB2BlockMarkup.trimXMLWhitespace(value)
        let pattern = #"\A-?([0-9]{4}|[1-9][0-9]{4,})(?:Z|[+-](?:(?:0[0-9]|1[0-3]):[0-5][0-9]|14:00))?\z"#
        return lexical.range(of: pattern, options: .regularExpression) != nil && !lexical.hasPrefix("0000")
            && !lexical.hasPrefix("-0000")
    }
}
