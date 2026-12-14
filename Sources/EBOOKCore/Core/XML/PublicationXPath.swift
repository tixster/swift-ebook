package import Foundation
import XML2

/// A compiled XPath 1.0 query. Use prefixes for namespaced elements.
public struct PublicationXPath: ~Copyable {
    public enum Failure: Error, Equatable {
        case unsupportedExpression(String)
        case expectedNodeSet
        case expectedString
        case expectedNumber
        case expectedBool
        case invalidVariable(String)
        case expectedSingleElement(String)
    }

    public struct Match: Equatable, Sendable {
        public enum Kind: Sendable {
            case element, attribute, text, comment, processingInstruction, namespace, document
        }
        public let kind: Kind
        public let name: String
        public let value: String
        public let attributes: [String: String]
    }

    /// Bind values by name without the leading dollar sign.
    public typealias Variables = [String: Variable]

    public enum Variable: Equatable, Sendable, ExpressibleByStringLiteral, ExpressibleByIntegerLiteral,
        ExpressibleByFloatLiteral, ExpressibleByBooleanLiteral
    {
        case string(String)
        case number(Double)
        case boolean(Bool)

        public init(stringLiteral value: String) { self = .string(value) }
        public init(integerLiteral value: Int) { self = .number(Double(value)) }
        public init(floatLiteral value: Double) { self = .number(value) }
        public init(booleanLiteral value: Bool) { self = .boolean(value) }

        fileprivate var scalar: XPathScalar {
            switch self {
            case .string(let value): .string(value)
            case .number(let value): .number(value)
            case .boolean(let value): .boolean(value)
            }
        }
    }

    /// An owned result that can outlive the source document.
    public enum Result: Equatable, Sendable {
        case nodes([Match])
        case string(String)
        case number(Double)
        case boolean(Bool)
    }

    public static let namespaces = [
        "fb": XMLNamespace.fictionBook, "xhtml": XMLNamespace.xhtml, "svg": XMLNamespace.svg,
        "xlink": XMLNamespace.xlink, "epub": XMLNamespace.epub, "opf": XMLNamespace.opf,
        "dc": XMLNamespace.dublinCore, "xml": "http://www.w3.org/XML/1998/namespace",
    ]

    private let compiled: XPathExpression
    private let selector: XPathExpression?
    private let prefixes: [String: String]

    /// Compile once and reuse across documents. Prefixes override the built-in namespace table.
    /// A relative selector must identify exactly one element in the source document.
    public init(_ expression: String, relativeTo selector: String? = nil, namespaces: [String: String] = [:]) throws {
        let compiled = try Self.compile(expression)
        let origin = try Self.compileSelector(selector)
        prefixes = Self.namespaces.merging(namespaces) { _, value in value }
        self.compiled = compiled
        self.selector = origin
    }

    private static func compileSelector(_ selector: String?) throws -> XPathExpression? {
        guard let selector else { return nil }
        return try compile(selector)
    }

    private static func compile(_ expression: String) throws -> XPathExpression {
        do {
            return try XPathExpression(expression)
        } catch {
            throw Failure.unsupportedExpression(expression)
        }
    }

    package func evaluate(
        data: Data,
        html: Bool = false,
        fromRoot: Bool = false,
        variables: Variables = [:]
    ) throws -> Result {
        let document = try PublicationXML.parse(data, html: html)
        return try evaluate(in: document, fromRoot: fromRoot, variables: variables)
    }

    private func evaluate(
        _ expression: borrowing XPathExpression,
        in document: borrowing XML2.XMLDocument,
        origin: XML2.XMLElement?,
        variables: Variables
    ) throws -> XPathResult {
        do {
            var context: XPathContext
            if let origin {
                context = try origin.xpathContext(namespaces: prefixes)
            } else {
                context = try document.xpathContext(namespaces: prefixes)
            }
            for (name, value) in variables {
                let local: String
                let uri: String?
                if let colon = name.firstIndex(of: ":") {
                    let prefix = String(name[..<colon])
                    guard let binding = prefixes[prefix] else { throw Failure.invalidVariable(name) }
                    local = String(name[name.index(after: colon)...])
                    uri = binding
                } else {
                    local = name
                    uri = nil
                }
                do {
                    try context.setVariable(local, to: value.scalar, namespaceURI: uri)
                } catch {
                    throw Failure.invalidVariable(name)
                }
            }
            return try context.evaluate(expression)
        } catch let failure as Failure {
            throw failure
        } catch {
            throw Failure.unsupportedExpression(expression.source)
        }
    }

    func evaluate(
        in document: borrowing XML2.XMLDocument,
        fromRoot: Bool = false,
        variables: Variables
    ) throws -> Result {
        var origin = fromRoot ? document.root : nil
        switch selector {
        case .none: break
        case let .some(selector):
            let selected = try evaluate(selector, in: document, origin: origin, variables: variables)
            guard case .nodes(let nodes) = selected, nodes.count == 1, let element = nodes.first?.element else {
                throw Failure.expectedSingleElement(selector.source)
            }
            origin = element
        }
        switch try evaluate(compiled, in: document, origin: origin, variables: variables) {
        case .string(let value): return .string(value)
        case .number(let value): return .number(value)
        case .boolean(let value): return .boolean(value)
        case .nodes(let nodes):
            return .nodes(
                nodes.compactMap { item in
                    switch item {
                    case .document:
                        return Match(
                            kind: .document,
                            name: "#document",
                            value: document.root?.text ?? "",
                            attributes: [:]
                        )
                    case let .namespace(ns):
                        return Match(kind: .namespace, name: ns.prefix ?? "", value: ns.uri, attributes: [:])
                    case let .attribute(attribute):
                        return Match(
                            kind: .attribute,
                            name: PublicationXML.qualified(attribute.name, attribute.prefix),
                            value: attribute.value,
                            attributes: [:]
                        )
                    case let .node(node):
                        if let element = node.element {
                            return Match(
                                kind: .element,
                                name: PublicationXML.qualified(element.name, element.prefix),
                                value: element.text,
                                attributes: PublicationXML.attributes(element.attributes, element.namespaceDeclarations)
                            )
                        }
                        switch node.kind {
                        case .text, .cdata: return Match(kind: .text, name: "#text", value: node.text, attributes: [:])
                        case .comment: return Match(kind: .comment, name: "#comment", value: node.text, attributes: [:])
                        case .processingInstruction:
                            return Match(
                                kind: .processingInstruction,
                                name: node.name ?? "",
                                value: node.text,
                                attributes: [:]
                            )
                        default: return nil
                        }
                    }
                }
            )
        }
    }
}
