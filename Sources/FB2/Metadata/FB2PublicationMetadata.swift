package import EBOOKCore
import Foundation

extension FB2 {
    package static let publicationEditionFields: [(group: String, element: String, name: String)] = [
        ("title-info", "src-lang", "source-language"),
        ("document-info", "program-used", "production-software"),
        ("document-info", "date", "document-date"),
        ("document-info", "src-ocr", "ocr-credit"),
        ("document-info", "version", "document-version"),
        ("publish-info", "book-name", "print-title"),
        ("publish-info", "city", "publication-place"),
        ("publish-info", "year", "publication-year"),
    ]

    package static func publicationMetadata(in root: PublicationXML.Element) -> PublicationMetadata {
        let description = root.first("description", in: XMLNamespace.fictionBook)
        let title = description?.first("title-info")
        let document = description?.first("document-info")
        let publication = description?.first("publish-info")
        var metadata = PublicationMetadata(
            title: title?.first("book-title")?.text,
            language: title?.first("lang")?.text,
            identifier: document?.first("id")?.text
        )
        metadata[.description] =
            title?.first("annotation").map {
                [$0.fb2Children.map(\.text).joined(separator: "\n")]
            } ?? []
        let keywords =
            title?.first("keywords")?.text.split(separator: ",").map {
                $0.trimmingCharacters(in: .whitespaces)
            } ?? []
        metadata[.subject] = (title?.all("genre").map(\.text) ?? []) + keywords
        metadata[.publisher] = publication?.first("publisher").map { [$0.text] } ?? []
        metadata[.date] =
            title?.first("date").map { [$0.attributes["value"] ?? $0.text] }
            ?? publication?.first("year").map { [$0.text] } ?? []
        metadata[.source] = document?.all("src-url").map(\.text) ?? []
        if let isbn = publication?.first("isbn")?.text, !isbn.isEmpty {
            metadata[.identifier].append("urn:isbn:" + isbn)
        }

        metadata.contributors =
            title?.fb2Children.compactMap { person in
                switch person.localName {
                case "author": publicationContributor(person, role: .author)
                case "translator": publicationContributor(person, role: .translator)
                default: nil
                }
            } ?? []
        metadata.series = title?.all("sequence").compactMap(FB2MetadataMarkup.series).map(publicationSeries) ?? []
        metadata.additional = publicationEditionFields.compactMap { group, element, name in
            description?.first(group)?.first(element).map {
                .init(name, value: $0.text, attributes: $0.attributes)
            }
        }
        for person in document?.all("author") ?? [] {
            if let author = publicationContributor(person, role: .author) {
                metadata.additional.append(.init("document-author", value: author.name))
            }
        }
        for entry in description?.all("custom-info") ?? [] {
            guard let name = entry.attributes["info-type"] else { continue }
            if name == CustomInfo.illustratorType {
                metadata.contributors.append(
                    .init(
                        name: entry.text,
                        roles: [.illustrator],
                        isCreator: false,
                        language: entry.attributes["xml:lang"]
                    )
                )
            } else if name.hasPrefix("dc:"), let field = PublicationMetadata.Field(rawValue: String(name.dropFirst(3)))
            {
                metadata[field].append(entry.text)
            } else {
                var attributes = entry.attributes
                attributes["info-type"] = nil
                metadata.additional.append(.init(name, value: entry.text, attributes: attributes))
            }
        }
        return metadata
    }

    private static func publicationContributor(
        _ person: PublicationXML.Element,
        role: PublicationMetadata.Contributor.Role
    ) -> PublicationMetadata.Contributor? {
        let author = FB2MetadataMarkup.author(person)
        let name = PublicationMetadata.Contributor.Name(
            first: author.firstName,
            middle: author.middleName,
            last: author.lastName,
            nickname: author.nickname
        )
        return name.displayName.map {
            .init(name: $0, roles: [role], isCreator: role == .author, nameComponents: name)
        }
    }

    private static func publicationSeries(_ series: Series) -> PublicationMetadata.Series {
        .init(name: series.name, position: series.number, children: series.children.map(publicationSeries))
    }
}
