public import EBOOKCore
import Foundation

extension EBOOK.Element {
    public func xpath(_ expression: String, namespaces: [String: String] = [:]) throws -> [PublicationXPath.Match] {
        try xpath(PublicationXPath(expression, namespaces: namespaces))
    }

    public func xpath(_ query: PublicationXPath) throws -> [PublicationXPath.Match] {
        try query.evaluate(PublicationXML(data: Data(markup().utf8)).root)
    }
}

extension EBOOK {
    public func xpath(
        _ expression: String,
        in chapterID: String,
        namespaces: [String: String] = [:]
    ) throws -> [PublicationXPath.Match] {
        guard let document = documents.first(where: { $0.id == chapterID }) else {
            throw Failure.unknownDocument(chapterID)
        }
        return try document.root.xpath(expression, namespaces: namespaces)
    }
}
