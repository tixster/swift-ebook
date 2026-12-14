import XML2

#if canImport(FoundationEssentials)
    package import FoundationEssentials
#else
    package import Foundation
#endif

/// Preserves the original XML structure, including unmodeled elements and ordered mixed content.
package struct PublicationXML: ~Copyable {
    package struct ParseError: Error {
        package let line: Int
        package let column: Int
        package let isEntityDeclaration: Bool
    }

    package let root: Element
    private let document: XML2.XMLDocument

    package enum Scope {
        case document
        case root
        case throughChild(name: String, namespace: String)
    }

    static func parse(_ data: Data, html: Bool = false) throws -> XML2.XMLDocument {
        _ = try XMLProlog.inspect(data)
        var failure: ParseError?
        do {
            let document = try XML2.XMLDocument(
                data: data,
                format: html ? .html : .xml,
                encoding: html && String(data: data, encoding: .utf8) != nil ? .utf8 : nil,
                options: [.mergeCDATA]
            ) { diagnostic in
                if !html, diagnostic.severity != .warning, failure == nil {
                    failure = ParseError(line: diagnostic.line, column: diagnostic.column, isEntityDeclaration: false)
                }
            }
            if let failure { throw failure }
            return document
        } catch let error as XMLError {
            throw failure ?? ParseError(error)
        }
    }

    package init(data: Data, scope: Scope = .document, html: Bool = false) throws {
        let document: XML2.XMLDocument
        switch scope {
        case .document:
            document = try Self.parse(data, html: html)
        default:
            document = try Self.parse(Prefix.read(data, scope: scope))
        }
        try self.init(document: document)
    }

    private init(document: consuming XML2.XMLDocument) throws {
        guard let root = document.root else {
            throw ParseError(line: 1, column: 1, isEntityDeclaration: false)
        }
        self.root = Element(root, html: document.format == .html)
        self.document = document
    }

    package func evaluateXPath(
        _ query: borrowing PublicationXPath,
        variables: PublicationXPath.Variables
    ) throws -> PublicationXPath.Result {
        try query.evaluate(in: document, variables: variables)
    }

    package func cloned() throws -> PublicationXML {
        try PublicationXML(document: document.clone())
    }

    package func serialized() throws -> Data {
        if document.format == .html {
            var writer = try Writer()
            try Node.element(root).write(to: &writer)
            return try writer.finish()
        }
        return try document.serialized(encoding: .utf8)
    }

    /// A lightweight handle. XML2 retains the tree even when a caller only keeps a subtree.
    package struct Element: Equatable {
        private let native: XML2.XMLElement
        private let html: Bool

        fileprivate init(_ native: XML2.XMLElement, html: Bool = false) {
            self.native = native
            self.html = html
        }

        package static func == (lhs: Self, rhs: Self) -> Bool { lhs.native.node == rhs.native.node }

        package var localName: String { native.name }
        package var qualifiedName: String { qualified(native.name, native.prefix) }
        package var namespace: String? { html ? XMLNamespace.xhtml : native.namespaceURI }
        package var text: String { native.text }

        package var attributes: [String: String] {
            var values = PublicationXML.attributes(native.attributes, native.namespaceDeclarations)
            if html && native.parent == nil { values["xmlns"] = XMLNamespace.xhtml }
            return values
        }

        package var namespaceDeclarations: [String: String] {
            var result: [String: String] = [:]
            var current: XML2.XMLElement? = native
            while let element = current {
                for ns in element.namespaceDeclarations {
                    let key = ns.prefix.map { "xmlns:" + $0 } ?? "xmlns"
                    if result[key] == nil { result[key] = ns.uri }
                }
                current = element.parent
            }
            if html { result["xmlns"] = XMLNamespace.xhtml }
            return result
        }

        package var elements: [Element] { native.childElements.map { Element($0, html: html) } }

        package var children: [Node] {
            native.childNodeSequence.compactMap { node in
                if let element = node.element { return .element(Element(element, html: html)) }
                switch node.kind {
                case .text, .cdata: return .text(node.text)
                case .comment: return .comment(node.text)
                case .processingInstruction: return .processingInstruction(node.name ?? "", node.text)
                default: return nil
                }
            }
        }

        package func matchesID(_ id: String) -> Bool {
            let attributes = self.attributes
            return [attributes[.id], attributes[.xmlID]].contains { value in
                value?.utf8.elementsEqual(id.utf8) == true
            }
        }

        package func path(to predicate: (Element) -> Bool) -> [Element]? {
            var path: [Element] = []
            func visit(_ element: Element) -> Bool {
                path.append(element)
                if predicate(element) { return true }
                for child in element.elements {
                    if visit(child) { return true }
                }
                path.removeLast()
                return false
            }
            return visit(self) ? path : nil
        }

        package func matches(_ name: String, in namespace: String) -> Bool {
            localName == name && self.namespace == namespace
        }

        package func first(_ name: String, in namespace: String) -> Element? {
            native.childElements.lazy.map { Element($0, html: html) }.first { $0.matches(name, in: namespace) }
        }

        package func all(_ name: String, in namespace: String) -> [Element] {
            elements.filter { $0.matches(name, in: namespace) }
        }

        package func attribute(_ name: String, in namespace: String) -> String? {
            native[attribute: name, namespaceURI: namespace]
        }

        package func namespaceURI(forPrefix prefix: String) -> String? {
            if prefix == "xml" { return "http://www.w3.org/XML/1998/namespace" }
            return namespaceDeclarations[prefix.isEmpty ? "xmlns" : "xmlns:" + prefix]
        }

        package func qualifiedAttributeName(_ name: String, in namespace: String) -> String? {
            native.attributes.first { $0.name == name && $0.namespaceURI == namespace }.map {
                qualified($0.name, $0.prefix)
            }
        }

        @discardableResult
        package func replaceChild(_ child: Element, with replacement: Element) throws -> Element {
            guard child.native.parent?.node == native.node,
                let installed = try child.native.node.replace(withCopyOf: replacement.native.node).element
            else { throw XMLError.invalidTreeOperation }
            return Element(installed)
        }

        @discardableResult
        package func insertChild(_ element: Element, before sibling: Element? = nil) throws -> Element {
            // XML2 appends copies. Restore the trailing nodes in their original mixed-content order.
            var trailing: [XML2.XMLNode] = []
            if let sibling {
                guard sibling.native.parent?.node == native.node else { throw XMLError.invalidTreeOperation }
                var current: XML2.XMLNode? = sibling.native.node
                while let node = current {
                    trailing.append(node)
                    current = node.nextSibling
                }
            }
            guard let installed = try element.native.node.copy(to: native).element else {
                throw XMLError.invalidTreeOperation
            }
            for node in trailing { try node.move(to: native) }
            return Element(installed)
        }

        package func removeChild(_ element: Element) throws {
            guard element.native.parent?.node == native.node else { return }
            try element.native.remove()
        }

        package func setAttribute(_ name: String, to value: String?) throws {
            let parts = name.split(separator: ":", maxSplits: 1)
            var binding: XML2.XMLNamespace?
            if parts.count == 2 {
                let prefix = String(parts[0])
                guard let uri = namespaceURI(forPrefix: prefix) else { throw XMLError.invalidNamespace(prefix) }
                binding = .init(prefix: prefix, uri: uri)
            }
            let local = parts.last.map(String.init) ?? name
            if let value {
                try native.setAttribute(local, value: value, namespace: binding)
            } else {
                try native.removeAttribute(local, namespaceURI: binding?.uri)
            }
        }

        package func hasSameMarkup(as other: Element) -> Bool {
            qualifiedName == other.qualifiedName && attributes == other.attributes
                && children.elementsEqual(other.children) { left, right in
                    switch (left, right) {
                    case let (.element(a), .element(b)): a.hasSameMarkup(as: b)
                    case let (.text(a), .text(b)), let (.comment(a), .comment(b)): a == b
                    case let (.processingInstruction(a, b), .processingInstruction(c, d)): a == c && b == d
                    default: false
                    }
                }
        }

        package func replaceText(with value: String) -> Bool {
            guard native.childElements.isEmpty else { return false }
            do {
                let children = native.childNodes
                // setText validates before detaching the old children. Their handles remain
                // valid, so restore comments and instructions around the first text position.
                try native.setText(value)
                let firstText = children.firstIndex { $0.kind == .text || $0.kind == .cdata } ?? 0
                let replacement = native.childNodeSequence.first
                for (index, node) in children.enumerated() {
                    if index == firstText && index > 0 { try replacement?.move(to: native) }
                    if node.kind == .comment || node.kind == .processingInstruction {
                        try node.move(to: native)
                    }
                }
                return true
            } catch { return false }
        }
    }

    package enum Node {
        case element(Element)
        case text(String)
        case comment(String)
        case processingInstruction(String, String)

        var element: Element? {
            if case let .element(element) = self { element } else { nil }
        }

        func write(to writer: inout Writer) throws {
            switch self {
            case let .text(value): try writer.text(value)
            case let .comment(value): try writer.comment(value)
            case let .processingInstruction(target, data): try writer.instruction(target, data)
            case let .element(element):
                try writer.element(element.qualifiedName, attributes: element.attributes) { writer in
                    for child in element.children { try child.write(to: &writer) }
                }
            }
        }
    }

    /// Resolve qualified names in the destination scope, including moved subtrees.
    package struct Writer: ~Copyable {
        private var output: XMLWriter
        private var bindings = ["xml": "http://www.w3.org/XML/1998/namespace"]

        package init() throws { output = try XMLWriter() }

        package mutating func element(
            _ name: String,
            attributes: [String: String],
            content: (inout Writer) throws -> Void
        ) throws {
            let inherited = bindings
            defer { bindings = inherited }
            let sorted = attributes.sorted { $0.key < $1.key }
            var declarations: [XML2.XMLNamespace] = []
            for (key, uri) in sorted where key == "xmlns" || key.hasPrefix("xmlns:") {
                let prefix = key == "xmlns" ? nil : String(key.dropFirst(6))
                bindings[prefix ?? ""] = uri
                declarations.append(.init(prefix: prefix, uri: uri))
            }
            let tag = try resolve(name, attribute: false)
            try output.write(.startElement(tag, attributes: [], namespaces: declarations))
            for (key, value) in sorted where key != "xmlns" && !key.hasPrefix("xmlns:") {
                let field = try resolve(key, attribute: true)
                let ns = field.namespaceURI.map { XML2.XMLNamespace(prefix: field.prefix, uri: $0) }
                try output.writeAttribute(field.localName, value: value, namespace: ns)
            }
            try content(&self)
            try output.endElement()
        }

        private func resolve(_ key: String, attribute: Bool) throws -> XMLName {
            guard let colon = key.firstIndex(of: ":") else {
                return XMLName(key, namespaceURI: attribute ? nil : bindings[""])
            }
            let prefix = String(key[..<colon])
            guard !prefix.isEmpty, let uri = bindings[prefix] else { throw XMLError.invalidNamespace(prefix) }
            return XMLName(String(key[key.index(after: colon)...]), prefix: prefix, namespaceURI: uri)
        }

        package mutating func text(_ value: String) throws { try output.writeText(value) }
        package mutating func comment(_ value: String) throws { try output.write(.comment(value)) }
        package mutating func instruction(_ target: String, _ data: String) throws {
            try output.write(.processingInstruction(target: target, data: data))
        }
        package mutating func finish() throws -> Data { try output.finish() }
    }

    /// Finalize complete, generated documents after assembling format-specific fragments.
    package static func encode(_ markup: String) throws -> Data {
        try parse(Data(markup.utf8)).serialized(encoding: .utf8)
    }

    package static func escape(_ value: String, attribute: Bool = false) -> String {
        var result = ""
        for scalar in value.unicodeScalars {
            switch scalar {
            case "&": result += "&amp;"
            case "<": result += "&lt;"
            case ">": result += "&gt;"
            case "\"" where attribute: result += "&quot;"
            case "\t" where attribute: result += "&#x9;"
            case "\n" where attribute: result += "&#xA;"
            case "\r": result += "&#xD;"
            default: result.unicodeScalars.append(scalar)
            }
        }
        return result
    }

    package static func isNCName(_ id: String) -> Bool {
        func isNameStart(_ scalar: Unicode.Scalar) -> Bool {
            switch scalar.value {
            case 65...90, 95, 97...122, 0xC0...0xD6, 0xD8...0xF6, 0xF8...0x2FF, 0x370...0x37D,
                0x37F...0x1FFF, 0x200C...0x200D, 0x2070...0x218F, 0x2C00...0x2FEF, 0x3001...0xD7FF,
                0xF900...0xFDCF, 0xFDF0...0xFFFD, 0x10000...0xEFFFF:
                true
            default: false
            }
        }
        guard let first = id.unicodeScalars.first, isNameStart(first) else { return false }
        return id.unicodeScalars.dropFirst().allSatisfy { scalar in
            switch scalar.value {
            case 45, 46, 48...57, 0xB7, 0x300...0x36F, 0x203F...0x2040: true
            default: isNameStart(scalar)
            }
        }
    }

    package static func isQualifiedName(_ name: String) -> Bool {
        let components = name.split(separator: ":", omittingEmptySubsequences: false)
        return (1...2).contains(components.count) && components.allSatisfy { isNCName(String($0)) }
    }

    /// Stream just the requested prefix, closing the open elements before creating the small DOM.
    private final class Prefix {
        private let scope: Scope
        private var writer: XMLWriter
        private var depth = 0
        private var finished = false

        init(scope: Scope) throws {
            self.scope = scope
            writer = try XMLWriter()
        }

        static func read(_ data: Data, scope: Scope) throws -> Data {
            let doctype = try XMLProlog.inspect(data)
            let prefix = try Prefix(scope: scope)
            do {
                var parser = try XMLPushParser(onEvent: prefix.receive)
                if let doctype {
                    try parser.feed(data.span.extracting(..<doctype.lowerBound))
                    try parser.feed(data.span.extracting(doctype.upperBound...))
                } else {
                    try parser.feed(data)
                }
                try parser.finish()
            } catch XMLError.invalidStreamState where prefix.finished {
                // Intentional stop at the scope boundary.
            } catch {
                throw ParseError(error)
            }
            for _ in 0..<prefix.depth { try prefix.writer.endElement() }
            return try prefix.writer.finish()
        }

        private func receive(_ event: XMLEvent) throws {
            try writer.write(event)
            switch event {
            case .startElement:
                depth += 1
                if case .root = scope { finished = true }
            case let .endElement(name):
                depth -= 1
                if depth == 1, case let .throughChild(local, uri) = scope,
                    name.localName == local, name.namespaceURI == uri
                {
                    finished = true
                }
            default: break
            }
            if finished { throw XMLError.invalidStreamState }
        }
    }

    static func attributes(_ attributes: [XMLAttribute], _ namespaces: [XML2.XMLNamespace]) -> [String: String] {
        var result: [String: String] = [:]
        for item in attributes { result[qualified(item.name, item.prefix)] = item.value }
        for ns in namespaces { result[ns.prefix.map { "xmlns:" + $0 } ?? "xmlns"] = ns.uri }
        return result
    }

    static func qualified(_ local: String, _ prefix: String?) -> String {
        prefix.map { $0 + ":" + local } ?? local
    }
}

extension PublicationXML.ParseError {
    init(_ error: XMLError) {
        if case let .parse(_, line, column) = error {
            self.init(line: line, column: column, isEntityDeclaration: false)
        } else {
            self.init(line: 0, column: 0, isEntityDeclaration: false)
        }
    }
}
