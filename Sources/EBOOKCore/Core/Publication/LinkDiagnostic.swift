/// A problem with a local link or anchor in a publication.
public struct LinkDiagnostic: Equatable, Sendable {
    public enum Code: Equatable, Sendable {
        case invalidReference
        case missingDocument
        case missingAnchor
        case duplicateAnchor
        case unreadableDocument
    }

    public let code: Code
    /// The archive path of the referring document, or the XML path of an FB2 link.
    public let source: String
    public let href: String?
    /// The resolved archive path and optional fragment, or the FB2 fragment.
    public let target: String?

    package init(code: Code, source: String, href: String? = nil, target: String? = nil) {
        self.code = code
        self.source = source
        self.href = href
        self.target = target
    }
}
