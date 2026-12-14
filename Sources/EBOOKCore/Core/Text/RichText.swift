/// Ordered text and inline markup. An element can contain more text or nested elements.
public enum RichText: Equatable, Sendable {
    /// A run of text.
    case text(String)
    /// A structured element and its contents.
    case element(Inline)
    /// A link or reference to a note.
    case noteReference(NoteReference)

    public struct Inline: Equatable, Sendable {
        /// Identifies the type of `RichText.Inline`.
        public enum Kind: Equatable, Sendable {
            /// Bold emphasis.
            case bold
            /// Italic emphasis.
            case italic
            /// Underlined text.
            case underline
            /// Text with a line through it.
            case strikethrough
            /// Text positioned below the baseline.
            case subscriptText
            /// Text positioned above the baseline.
            case superscript
            /// An inline code fragment.
            case code
            /// A link to another location or resource.
            case link
            /// An image in the content.
            case image
            /// An explicit line break.
            case lineBreak
            /// An inline container for text and other inline content.
            case span
            /// An inline element whose tag is supplied by the caller.
            case other(String)
        }

        /// Inline formatting that can be applied to text.
        public enum Formatting: Hashable, Sendable {
            /// Bold emphasis.
            case bold
            /// Italic emphasis.
            case italic
            /// Underlined text.
            case underline
            /// Text with a line through it.
            case strikethrough
            /// Text positioned below the baseline.
            case subscriptText
            /// Text positioned above the baseline.
            case superscript
        }

        /// Semantic role of an inline link.
        public enum LinkRole: Equatable, Sendable {
            /// A link or reference to a note.
            case noteReference
            /// A link from a note back to its reference.
            case backlink
        }

        public let kind: Kind
        /// Markup attributes such as `href`, `class`, `style` and `alt`.
        public let attributes: [String: String]
        public let children: [RichText]
        /// The semantic role of a link when the publication format conveys one.
        public let linkRole: LinkRole?

        /// Creates a `Inline` value.
        ///
        /// - Parameters:
        ///   - kind: Variant controlling how the element or metadata is represented.
        ///   - children: Nested elements or entries in document order.
        ///   - attributes: Attributes to write on the element, keyed by qualified name.
        ///   - linkRole: Semantic role of the inline link.
        public init(
            _ kind: Kind,
            children: [RichText] = [],
            attributes: [String: String] = [:],
            linkRole: LinkRole? = nil
        ) {
            self.kind = kind
            self.attributes = attributes
            self.children = children
            self.linkRole = linkRole
        }

        public var href: String? { attributes[.href] }

        /// Formatting represented directly by the inline element.
        public var formatting: Set<Formatting> {
            switch kind {
            case .bold: [.bold]
            case .italic: [.italic]
            case .underline: [.underline]
            case .strikethrough: [.strikethrough]
            case .subscriptText: [.subscriptText]
            case .superscript: [.superscript]
            default: []
            }
        }
    }

    /// - Parameters:
    ///   - children: Nested elements or entries in document order.
    public static func bold(_ children: [RichText]) -> Self { .element(.init(.bold, children: children)) }
    /// - Parameters:
    ///   - children: Nested elements or entries in document order.
    public static func italic(_ children: [RichText]) -> Self { .element(.init(.italic, children: children)) }

    /// - Parameters:
    ///   - href: Link target, resolved relative to the containing document when relative.
    ///   - children: Nested elements or entries in document order.
    public static func link(to href: String, _ children: [RichText]) -> Self {
        .element(.init(.link, children: children, attributes: [MarkupAttribute.href.rawValue: href]))
    }

    /// An XHTML ruby annotation. FictionBook renders the reading in parentheses.
    public static func ruby(_ base: String, reading: String) -> Self {
        .element(.init(.other("ruby"), children: [.text(base), .element(.init(.other("rt"), children: [.text(reading)]))]))
    }

    public var plainText: String {
        switch self {
        case let .text(value): value
        case let .element(element) where element.kind == .other("rt"):
            " (" + element.children.map(\.plainText).joined() + ")"
        case let .element(element):
            element.kind == .lineBreak ? "\n" : element.children.map(\.plainText).joined()
        case let .noteReference(reference):
            reference.label?.map(\.plainText).joined() ?? ""
        }
    }
}

public struct TextBlock: Equatable, Sendable {
    /// Identifies the type of `TextBlock`.
    public enum Kind: Equatable, Sendable {
        /// A paragraph of content.
        case paragraph
        /// A heading with an explicit level.
        case heading(level: Int)
    }

    public let kind: Kind
    public let attributes: [String: String]
    public let content: [RichText]

    /// Creates a `TextBlock` value.
    ///
    /// - Parameters:
    ///   - kind: Variant controlling how the element or metadata is represented.
    ///   - content: Content to store, in document order when supplied as an array.
    ///   - attributes: Attributes to write on the element, keyed by qualified name.
    public init(_ kind: Kind = .paragraph, content: [RichText], attributes: [String: String] = [:]) {
        self.kind = kind
        self.attributes = attributes
        self.content = content
    }

    public var plainText: String { content.map(\.plainText).joined() }
}

/// Errors found while reading or writing structured rich text.
public enum RichTextError: Error, Equatable {
    /// The supplied element name is invalid for XML output.
    case invalidElementName(String)
    /// The supplied attribute name is invalid for XML output.
    case invalidAttributeName(String)
    /// The element is missing a required attribute.
    case missingAttribute(element: String, name: String)
    /// The element contains children that are invalid for its kind.
    case unexpectedChildren(String)
    /// A link is nested inside another link.
    case nestedLink
    /// The heading level falls outside the supported range.
    case invalidHeadingLevel(Int)
}
