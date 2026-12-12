import EBOOKCore
import FB2
import Foundation

enum FB2Metadata {
    typealias Element = EBOOK.Element
    static func write(_ book: EBOOK, conversion: FB2Projection) throws -> Element {
        let metadata = book.metadata
        let title = try book.requiredTitle()
        let language = metadata.language ?? "und"

        func extra(_ key: String, tag: String) -> Element? {
            metadata.additional.first(where: { $0.kind == .custom && $0.name == key }).map {
                Element(
                    tag,
                    text: $0.value,
                    attributes: $0.attributes.filter { [.xmlLang, .value].contains(MarkupAttribute(rawValue: $0.key)) }
                )
            }
        }
        func group(_ name: String, _ fields: [Element?]) -> Element {
            Element(name, children: fields.compactMap { $0 }.map(EBOOK.Node.element))
        }

        let genres = metadata[.subject].filter { FB2.authoringGenres.contains($0) }
        let keywords = metadata[.subject].filter { !FB2.authoringGenres.contains($0) }
        let authors = metadata.contributors.filter { $0.roles.contains(.author) || ($0.isCreator && $0.roles.isEmpty) }
        let translators = metadata.contributors.filter { $0.roles.contains(.translator) }
        let annotations = metadata[.description].flatMap { $0.components(separatedBy: .newlines) }
        var cover = book.coverResourceID.flatMap { conversion.image(resourceID: $0) }
        for key in ["alt", "title", "id"] { cover?.attributes[key] = book.coverAttributes[key] }
        var titleFields: [Element?] = (genres.isEmpty ? ["unrecognised"] : genres).map { Element("genre", text: $0) }
        titleFields +=
            authors.isEmpty
            ? [person("author", .init(name: "Unknown"))]
            : authors.map { person("author", $0) }
        titleFields += [
            Element("book-title", text: title),
            annotations.isEmpty ? nil : group("annotation", annotations.map { Element(.p, text: $0) }),
            keywords.isEmpty ? nil : Element("keywords", text: keywords.joined(separator: ", ")),
            metadata[.date].first.map { Element(.date, text: $0) },
            cover.map { group("coverpage", [$0]) },
            Element("lang", text: language),
            extra("source-language", tag: "src-lang"),
        ]
        titleFields += translators.map { person("translator", $0) }
        titleFields += metadata.series.map(writeSeries)

        let documentAuthors = metadata.additional.filter { $0.name == "document-author" }.map {
            person("author", .init(name: $0.value))
        }
        var documentFields: [Element?] =
            documentAuthors.isEmpty
            ? [person("author", .init(name: "Unknown"))] : documentAuthors
        documentFields += [
            extra("production-software", tag: "program-used"),
            extra("document-date", tag: "date")
                ?? Element(.date, text: Date.now.formatted(.iso8601.year().month().day())),
        ]
        documentFields += metadata[.source].map { Element("src-url", text: $0) }
        documentFields += [
            extra("ocr-credit", tag: "src-ocr"),
            Element("id", text: metadata.identifier ?? book.generatedIdentifier),
            extra("document-version", tag: "version") ?? Element("version", text: "1.0"),
        ]
        let isbn = metadata[.identifier].first { $0.lowercased().hasPrefix("urn:isbn:") }.map {
            String($0.dropFirst(9))
        }
        let publicationFields = [
            extra("print-title", tag: "book-name"),
            metadata[.publisher].first.map { Element("publisher", text: $0) },
            extra("publication-place", tag: "city"), extra("publication-year", tag: "year"),
            isbn.map { Element("isbn", text: $0) },
        ]
        var description = [group("title-info", titleFields), group("document-info", documentFields)]
        let publication = group("publish-info", publicationFields)
        if !publication.children.isEmpty { description.append(publication) }

        let mapped = Set(FB2.publicationEditionFields.map { $0.name } + ["document-author"])
        description += metadata.additional.filter { !mapped.contains($0.name) }.map {
            custom($0.name, $0.value, language: $0.attributes[.xmlLang])
        }
        description += metadata.contributors.compactMap { contributor in
            if contributor.roles.contains(.illustrator) {
                return custom("illustrator", contributor.name, language: contributor.language)
            }
            if !authors.contains(contributor), !translators.contains(contributor) {
                return custom("contributor", contributor.name, language: contributor.language)
            }
            return nil
        }
        for field in PublicationMetadata.Field.allCases {
            let extra: [String]
            switch field {
            case .subject, .description, .source: continue
            case .identifier: extra = metadata[field].dropFirst().filter { !$0.lowercased().hasPrefix("urn:isbn:") }
            case .language, .title, .date, .publisher: extra = Array(metadata[field].dropFirst())
            default: extra = metadata[field]
            }
            description += extra.map { custom("dc:" + field.rawValue, $0) }
        }
        return group("description", description)
    }

    private static func custom(_ name: String, _ value: String, language: String? = nil) -> Element {
        var attributes = ["info-type": name]
        attributes[.xmlLang] = language
        return Element("custom-info", text: value, attributes: attributes)
    }

    private static func person(_ tag: String, _ contributor: PublicationMetadata.Contributor) -> Element {
        let values: [(String, String?)]
        if let name = contributor.nameComponents, name.displayName == contributor.name,
            name.first != nil, name.last != nil
        {
            values = [
                ("first-name", name.first), ("middle-name", name.middle),
                ("last-name", name.last), ("nickname", name.nickname),
            ]
        } else {
            values = [("nickname", contributor.name)]
        }
        return Element(
            tag,
            children: values.compactMap { name, value in value.map { .element(Element(name, text: $0)) } }
        )
    }

    private static func writeSeries(_ series: PublicationMetadata.Series) -> Element {
        var attributes = ["name": series.name]
        if let number = series.position {
            let digits = number.first == "+" || number.first == "-" ? number.dropFirst() : number[...]
            if !digits.isEmpty, digits.utf8.allSatisfy({ (48...57).contains($0) }) { attributes[.number] = number }
        }
        return Element("sequence", attributes: attributes, children: series.children.map { .element(writeSeries($0)) })
    }
}

extension EBOOK {
    func requiredTitle() throws -> String {
        guard let title = metadata.title, title.contains(where: { !$0.isWhitespace }) else {
            throw Failure.missingField("title")
        }
        return title
    }
}
