public import EBOOKCore
public import Foundation

extension EBOOK {
    /// A node in `EBOOK`.
    public enum Node: Equatable, Sendable {
        /// A run of text.
        case text(String)
        /// A structured element and its contents.
        case element(Element)
        /// An XML comment in the document tree.
        case comment(String)
        /// An XML processing instruction with a target and data.
        case processingInstruction(target: String, data: String)

        /// Registers an image when this node is added to a chapter through the book or builder.
        public static func image(
            data: Data,
            mediaType: MediaType? = nil,
            alternativeText: String = "",
            attributes: [String: String] = [:]
        ) -> Self {
            .element(
                Element(asset: .image, data: data, mediaType: mediaType, label: alternativeText, attributes: attributes)
            )
        }

        public var element: Element? {
            if case let .element(element) = self { element } else { nil }
        }

        public var text: String {
            switch self {
            case let .text(text): text
            case let .element(element): element.text
            case .comment, .processingInstruction: ""
            }
        }
    }

    /// Editable mixed content, with arbitrary XML names, attributes and nesting.
    /// Names and attributes use XML qualified names, with namespace declarations in the attributes.
    public struct Element: Equatable, Sendable {
        public var name: String
        public var attributes: [String: String]
        public var children: [Node]
        indirect enum Pending: Equatable, Sendable {
            case asset(AssetKind, Data, MediaType?)
            case note(NoteReference)
        }
        var pending: Pending?

        init(asset: AssetKind, data: Data, mediaType: MediaType?, label: String, attributes: [String: String] = [:]) {
            switch asset {
            case .image:
                self.init(.img, attributes: attributes)
                self.attributes[.alt] = label.isEmpty ? attributes[.alt] ?? "" : label
            case .audio, .video:
                self.init(asset.rawValue, text: label, attributes: ["controls": "controls"])
            case .attachment: self.init(.a, text: label)
            }
            pending = .asset(asset, data, mediaType)
        }

        /// Creates a `Element` value.
        ///
        /// - Parameters:
        ///   - name: Name of the element, metadata term, or contributor.
        ///   - attributes: Attributes to write on the element, keyed by qualified name.
        ///   - children: Nested elements or entries in document order.
        public init(_ name: String, attributes: [String: String] = [:], children: [Node] = []) {
            self.name = name
            self.attributes = attributes
            self.children = children
        }

        /// Creates a `Element` value.
        ///
        /// - Parameters:
        ///   - name: Name of the element, metadata term, or contributor.
        ///   - text: Text or textual reference carried by the element.
        ///   - attributes: Attributes to write on the element, keyed by qualified name.
        public init(_ name: String, text: String, attributes: [String: String] = [:]) {
            self.init(name, attributes: attributes, children: [.text(text)])
        }

        public var localName: String { name.split(separator: ":").last.map(String.init) ?? name }
        public var text: String { children.map(\.text).joined() }
        public var elements: [Element] { children.compactMap(\.element) }
        public var id: String? { attributes[.id] ?? attributes[.xmlID] }

        /// - Parameters:
        ///   - name: Name of the element, metadata term, or contributor.
        public subscript(child name: String) -> Element? {
            get { elements.first { $0.localName == name } }
            set {
                if let index = children.firstIndex(where: { $0.element?.localName == name }) {
                    if let newValue { children[index] = .element(newValue) } else { children.remove(at: index) }
                } else if let newValue {
                    children.append(.element(newValue))
                }
            }
        }

        /// - Parameters:
        ///   - data: Bytes of the publication or resource being read or stored.
        public static func parse(_ data: Data) throws -> Self {
            Self(try PublicationXML(data: data).root)
        }

        public func data() throws -> Data {
            let data = Data(("<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n" + (try markup())).utf8)
            _ = try PublicationXML(data: data)
            return data
        }
    }
}

extension EBOOK.Element {
    init(_ element: PublicationXML.Element, standalone: Bool = false) {
        var attributes = element.attributes
        if standalone {
            attributes.merge(element.namespaceDeclarations) { original, _ in original }
        }
        self.init(element.qualifiedName, attributes: attributes, children: element.children.compactMap(EBOOK.Node.init))
    }

    func markup() throws -> String {
        guard pending == nil else { throw EBOOK.Failure.invalidResource(name) }
        let contents = try children.map { try $0.markup() }.joined()
        return try RichTextXML.element(name, attributes: attributes, content: contents)
    }

    func descendants() -> [Self] {
        [self] + elements.flatMap { $0.descendants() }
    }

    func linkedAttribute(
        _ name: String,
        namespace: String = XMLNamespace.xlink,
        inherited: [String: String] = [:]
    ) -> String? {
        let scope = inherited.merging(attributes) { _, local in local }
        return attributes.first { attribute, _ in
            let parts = attribute.split(separator: ":", maxSplits: 1)
            return parts.count == 2 && parts[1] == name && scope["xmlns:" + parts[0]] == namespace
        }?.value
    }

}

extension EBOOK.Node {
    init?(_ node: PublicationXML.Node) {
        switch node {
        case let .text(value): self = .text(value)
        case let .element(element): self = .element(.init(element))
        case let .markup(value):
            if value.hasPrefix("<!--") {
                self = .comment(String(value.dropFirst(4).dropLast(3)))
            } else if value.hasPrefix("<?") {
                let parts = value.dropFirst(2).dropLast(2).split(separator: " ", maxSplits: 1)
                guard let target = parts.first else { return nil }
                self = .processingInstruction(
                    target: String(target),
                    data: parts.dropFirst().first.map(String.init) ?? ""
                )
            } else {
                return nil
            }
        }
    }

    func markup() throws -> String {
        switch self {
        case let .text(value): return PublicationXML.escape(value)
        case let .element(element): return try element.markup()
        case let .comment(value):
            guard !value.contains("--"), !value.hasSuffix("-") else { throw EBOOK.Failure.invalidDocument("comment") }
            return "<!--\(value)-->"
        case let .processingInstruction(target, data):
            guard PublicationXML.isQualifiedName(target), target.lowercased() != "xml", !data.contains("?>") else {
                throw EBOOK.Failure.invalidDocument(target)
            }
            return data.isEmpty ? "<?\(target)?>" : "<?\(target) \(data)?>"
        }
    }
}

extension EBOOK.Element {
    public var tag: MarkupTag { .init(rawValue: localName) }

    public init(_ tag: MarkupTag, attributes: [String: String] = [:], children: [EBOOK.Node] = []) {
        self.init(tag.rawValue, attributes: attributes, children: children)
    }

    public init(_ tag: MarkupTag, text: String, attributes: [String: String] = [:]) {
        self.init(tag.rawValue, text: text, attributes: attributes)
    }

    public subscript(child tag: MarkupTag) -> EBOOK.Element? {
        get { self[child: tag.rawValue] }
        set { self[child: tag.rawValue] = newValue }
    }
}

extension EBOOK.Element {
    /// Creates an element with typed attribute names.
    public init(_ tag: MarkupTag, attributes: [MarkupAttribute: String], children: [EBOOK.Node] = []) {
        self.init(
            tag,
            attributes: Dictionary(uniqueKeysWithValues: attributes.map { ($0.key.rawValue, $0.value) }),
            children: children
        )
    }

    public init(_ tag: MarkupTag, text: String, attributes: [MarkupAttribute: String]) {
        self.init(tag, attributes: attributes, children: [.text(text)])
    }
}
