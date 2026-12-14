public import EBOOKCore

extension EBOOK.Element: PublicationXPathQueryable {
    public func evaluateXPath(
        _ query: borrowing PublicationXPath, variables: PublicationXPath.Variables = [:]
    ) throws -> PublicationXPath.Result {
        try query.evaluate(data: data(), fromRoot: true, variables: variables)
    }
}

extension EBOOK: PublicationXPathResources {
    public func evaluateXPath(
        _ query: borrowing PublicationXPath, in chapterID: String, variables: PublicationXPath.Variables = [:]
    ) throws -> PublicationXPath.Result {
        guard let document = documents.first(where: { $0.id == chapterID }) else {
            throw Failure.unknownDocument(chapterID)
        }
        return try document.root.evaluateXPath(query, variables: variables)
    }
}
