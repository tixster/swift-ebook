#if canImport(FoundationEssentials)
    package import FoundationEssentials
    import class Foundation.NSObject
#else
    package import Foundation
#endif
#if canImport(FoundationXML)
    import FoundationXML
#elseif canImport(FoundationEssentials)
    import class Foundation.XMLParser
    import protocol Foundation.XMLParserDelegate
#endif

/// Preserves the original XML structure, including unmodeled elements and ordered mixed content.
package struct PublicationXML {
    package struct ParseError: Error {
        package let line: Int
        package let column: Int
        package let isEntityDeclaration: Bool
    }

    package let root: Element
    private let nodes: [Node]

    package enum Scope {
        case document
        case root
        case throughChild(name: String, namespace: String)
    }

    package init(data: Data, scope: Scope = .document) throws {
        if let location = XMLProlog.entityDeclaration(in: data) {
            throw ParseError(line: location.line, column: location.column, isEntityDeclaration: true)
        }
        let delegate = ParserDelegate()
        delegate.scope = scope
        let parser = XMLParser(data: data)
        parser.delegate = delegate
        parser.shouldProcessNamespaces = true
        parser.shouldReportNamespacePrefixes = true
        parser.externalEntityResolvingPolicy = .never
        let parsed = parser.parse()
        guard
            delegate.finishedScope
                || (parsed && !delegate.failed && parser.parserError == nil && delegate.elements.isEmpty),
            let root = delegate.nodes.compactMap(\.element).first
        else {
            throw ParseError(
                line: parser.lineNumber,
                column: parser.columnNumber,
                isEntityDeclaration: delegate.foundEntity
            )
        }
        self.nodes = delegate.nodes
        self.root = root
    }

    private init(root: Element, nodes: [Node]) {
        self.root = root
        self.nodes = nodes
    }

    package func cloned() -> PublicationXML {
        let root = root.cloned()
        let nodes = nodes.map { node in
            node.element == nil ? node : .element(root)
        }
        return PublicationXML(root: root, nodes: nodes)
    }

    package func serialized() -> Data {
        var result = "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n"
        for node in nodes { node.appendXML(to: &result) }
        return Data(result.utf8)
    }

    package final class Element {
        package let localName: String
        package let qualifiedName: String
        package let namespace: String?
        package private(set) var attributes: [String: String]
        private let namespaceScope: [String: String]
        package fileprivate(set) var children: [Node] = []

        init(
            name: String,
            qualifiedName: String,
            namespace: String?,
            attributes: [String: String],
            scope: [String: String]
        ) {
            self.localName = name
            self.qualifiedName = qualifiedName
            self.namespace = namespace
            self.attributes = attributes
            self.namespaceScope = scope
        }

        fileprivate func cloned() -> Element {
            let copy = Element(
                name: localName,
                qualifiedName: qualifiedName,
                namespace: namespace,
                attributes: attributes,
                scope: namespaceScope
            )
            copy.children = children.map { node in
                guard let element = node.element else { return node }
                return .element(element.cloned())
            }
            return copy
        }

        package var namespaceDeclarations: [String: String] {
            Dictionary(uniqueKeysWithValues: namespaceScope.map { prefix, uri in
                (prefix.isEmpty ? "xmlns" : "xmlns:" + prefix, uri)
            })
        }

        package var elements: [Element] { children.compactMap(\.element) }

        package func matchesID(_ id: String) -> Bool {
            [attributes["id"], attributes["xml:id"]].contains { value in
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

        package var text: String {
            children.compactMap { child in
                switch child {
                case let .text(value): value
                case let .element(element): element.text
                case .markup: nil
                }
            }.joined()
        }

        package func matches(_ name: String, in namespace: String) -> Bool {
            localName == name && self.namespace == namespace
        }

        package func first(_ name: String, in namespace: String) -> Element? {
            children.lazy.compactMap(\.element).first { $0.matches(name, in: namespace) }
        }

        package func all(_ name: String, in namespace: String) -> [Element] {
            elements.filter { $0.matches(name, in: namespace) }
        }

        package func attribute(_ name: String, in namespace: String) -> String? {
            qualifiedAttributeName(name, in: namespace).flatMap { attributes[$0] }
        }

        package func namespaceURI(forPrefix prefix: String) -> String? {
            namespaceScope[prefix]
        }

        package func qualifiedAttributeName(_ name: String, in namespace: String) -> String? {
            attributes.keys.first { key in
                let parts = key.split(separator: ":", maxSplits: 1)
                return parts.count == 2 && parts[1] == name && namespaceScope[String(parts[0])] == namespace
            }
        }

        package func replaceChild(_ child: Element, with replacement: Element) -> Bool {
            guard let index = children.firstIndex(where: { $0.element === child }) else { return false }
            children[index] = .element(replacement)
            return true
        }

        package func insertChild(_ element: Element, before sibling: Element? = nil) {
            let index = sibling.flatMap { sibling in children.firstIndex { $0.element === sibling } }
            children.insert(.element(element), at: index ?? children.endIndex)
        }

        package func removeChild(_ element: Element) {
            children.removeAll { $0.element === element }
        }

        package func setAttribute(_ name: String, to value: String?) {
            attributes[name] = value
        }

        package func serializedMarkup() -> String {
            var result = ""
            Node.element(self).appendXML(to: &result)
            return result
        }

        package func replaceText(with value: String) -> Bool {
            guard elements.isEmpty,
                value.unicodeScalars.allSatisfy({ scalar in
                    switch scalar.value {
                    case 0x9, 0xA, 0xD, 0x20...0xD7FF, 0xE000...0xFFFD, 0x10000...0x10FFFF: true
                    default: false
                    }
                })
            else { return false }
            var replaced = false
            children = children.compactMap { child in
                guard case .text = child else { return child }
                guard !replaced else { return nil }
                replaced = true
                return .text(value)
            }
            if !replaced { children.insert(.text(value), at: 0) }
            return true
        }
    }

    package enum Node {
        case element(Element)
        case text(String)
        case markup(String)

        var element: Element? {
            if case let .element(element) = self { element } else { nil }
        }

        func appendXML(to result: inout String) {
            switch self {
            case let .element(element):
                result += "<\(element.qualifiedName)"
                for (name, value) in element.attributes.sorted(by: { $0.key < $1.key }) {
                    result += " \(name)=\"\(PublicationXML.escape(value, attribute: true))\""
                }
                if element.children.isEmpty {
                    result += "/>"
                } else {
                    result += ">"
                    for child in element.children { child.appendXML(to: &result) }
                    result += "</\(element.qualifiedName)>"
                }
            case let .text(value):
                result += PublicationXML.escape(value, attribute: false)
            case let .markup(value):
                result += value
            }
        }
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

    private final class ParserDelegate: NSObject, XMLParserDelegate {
        var nodes: [Node] = []
        var elements: [Element] = []
        var failed = false
        var foundEntity = false
        var scope: Scope = .document
        var finishedScope = false

        // An intentional abort also makes parse() fail. Only accept it after a clean prefix.
        private func finish(_ parser: XMLParser) {
            guard !failed, !foundEntity, parser.parserError == nil else { return }
            finishedScope = true
            parser.abortParsing()
        }

        private var declarations: [String: String] = [:]
        private var namespaceScopes: [[String: String]] = []

        func parser(_ parser: XMLParser, didStartMappingPrefix prefix: String, toURI uri: String) {
            declarations[prefix] = uri
        }

        func parser(
            _ parser: XMLParser,
            didStartElement elementName: String,
            namespaceURI: String?,
            qualifiedName: String?,
            attributes: [String: String]
        ) {
            var attributes = attributes
            var scope = namespaceScopes.last ?? [:]
            for (prefix, uri) in declarations {
                attributes[prefix.isEmpty ? "xmlns" : "xmlns:\(prefix)"] = uri
                scope[prefix] = uri
            }
            declarations.removeAll(keepingCapacity: true)
            namespaceScopes.append(scope)

            let element = Element(
                name: elementName,
                qualifiedName: qualifiedName ?? elementName,
                namespace: namespaceURI,
                attributes: attributes,
                scope: scope
            )
            append(.element(element))
            elements.append(element)
            if case .root = self.scope { finish(parser) }
        }

        func parser(
            _ parser: XMLParser,
            didEndElement elementName: String,
            namespaceURI: String?,
            qualifiedName: String?
        ) {
            _ = elements.popLast()
            _ = namespaceScopes.popLast()
            if elements.count == 1, case let .throughChild(name, namespace) = scope,
                elementName == name, namespaceURI == namespace
            {
                finish(parser)
            }
        }

        func parser(_ parser: XMLParser, foundCharacters string: String) { append(.text(string)) }

        func parser(_ parser: XMLParser, foundIgnorableWhitespace whitespaceString: String) {
            append(.text(whitespaceString))
        }

        func parser(_ parser: XMLParser, foundCDATA cdata: Data) {
            append(.text(String(decoding: cdata, as: UTF8.self)))
        }

        func parser(_ parser: XMLParser, foundComment comment: String) { append(.markup("<!--\(comment)-->")) }

        func parser(_ parser: XMLParser, foundProcessingInstructionWithTarget target: String, data: String?) {
            let value = data.map { " \($0)" } ?? ""
            append(.markup("<?\(target)\(value)?>"))
        }

        func parser(_ parser: XMLParser, parseErrorOccurred parseError: any Error) { failed = true }

        func parser(_ parser: XMLParser, foundInternalEntityDeclarationWithName name: String, value: String?) {
            failed = true
            foundEntity = true
            parser.abortParsing()
        }

        func parser(
            _ parser: XMLParser,
            foundExternalEntityDeclarationWithName name: String,
            publicID: String?,
            systemID: String?
        ) {
            failed = true
            foundEntity = true
            parser.abortParsing()
        }

        private func append(_ node: Node) {
            if let parent = elements.last {
                parent.children.append(node)
            } else {
                nodes.append(node)
            }
        }
    }
}
