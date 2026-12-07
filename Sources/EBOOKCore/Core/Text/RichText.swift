/// Ordered text and inline markup. An element can contain more text or nested elements.
public enum RichText: Equatable, Sendable {
    case text(String)
    case element(Inline)
    case noteReference(NoteReference)

    public struct Inline: Equatable, Sendable {
        public enum Kind: Equatable, Sendable {
            case bold
            case italic
            case underline
            case strikethrough
            case subscriptText
            case superscript
            case code
            case link
            case image
            case lineBreak
            case span
            case other(String)
        }

        public enum Formatting: Hashable, Sendable {
            case bold
            case italic
            case underline
            case strikethrough
            case subscriptText
            case superscript
        }

        public enum LinkRole: Equatable, Sendable {
            case noteReference
            case backlink
        }

        public let kind: Kind
        /// Markup attributes such as `href`, `class`, `style` and `alt`.
        public let attributes: [String: String]
        public let children: [RichText]
        /// The semantic role of a link when the publication format conveys one.
        public let linkRole: LinkRole?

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

        public var href: String? { attributes["href"] }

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

    public static func bold(_ children: [RichText]) -> Self { .element(.init(.bold, children: children)) }
    public static func italic(_ children: [RichText]) -> Self { .element(.init(.italic, children: children)) }

    public static func link(to href: String, _ children: [RichText]) -> Self {
        .element(.init(.link, children: children, attributes: ["href": href]))
    }

    public var plainText: String {
        switch self {
        case let .text(value): value
        case let .element(element):
            element.kind == .lineBreak ? "\n" : element.children.map(\.plainText).joined()
        case let .noteReference(reference):
            reference.label?.map(\.plainText).joined() ?? ""
        }
    }
}

public struct TextBlock: Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        case paragraph
        case heading(level: Int)
    }

    public let kind: Kind
    public let attributes: [String: String]
    public let content: [RichText]

    public init(_ kind: Kind = .paragraph, content: [RichText], attributes: [String: String] = [:]) {
        self.kind = kind
        self.attributes = attributes
        self.content = content
    }

    public var plainText: String { content.map(\.plainText).joined() }
}

public enum RichTextError: Error, Equatable {
    case invalidElementName(String)
    case invalidAttributeName(String)
    case missingAttribute(element: String, name: String)
    case unexpectedChildren(String)
    case nestedLink
    case invalidHeadingLevel(Int)
}
