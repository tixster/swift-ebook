/// A problem with a local link or anchor in a publication.
public struct LinkDiagnostic: Equatable, Sendable {
    /// Identifies the issue described by a diagnostic.
    public enum Code: Equatable, Sendable {
        /// The reference is empty or cannot be interpreted as a valid link.
        case invalidReference
        /// The link points to a document that is absent.
        case missingDocument
        /// The target document does not contain the referenced anchor.
        case missingAnchor
        /// Multiple elements declare the same anchor.
        case duplicateAnchor
        /// The target document could not be opened or parsed.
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
