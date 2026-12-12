import Foundation

/// A portable read-only subset of XPath location paths. Unprefixed element names match local names.
public struct PublicationXPath: Sendable {
    public enum Failure: Error, Equatable {
        case unsupportedExpression(String)
        case unknownPrefix(String)
    }

    public struct Match: Equatable, Sendable {
        public enum Kind: Sendable { case element, attribute, text }
        public let kind: Kind
        public let name: String
        public let value: String
        public let attributes: [String: String]
    }

    public static let namespaces = [
        "fb": XMLNamespace.fictionBook, "xhtml": XMLNamespace.xhtml, "svg": XMLNamespace.svg,
        "xlink": XMLNamespace.xlink, "epub": XMLNamespace.epub, "opf": XMLNamespace.opf,
        "dc": XMLNamespace.dublinCore, "xml": "http://www.w3.org/XML/1998/namespace",
    ]

    private struct Name: Sendable {
        let local: String
        let namespace: String?
        init(_ value: String, _ prefixes: [String: String]) throws {
            let parts = value.split(separator: ":", omittingEmptySubsequences: false).map(String.init)
            guard parts.count <= 2, let last = parts.last, last == "*" || PublicationXML.isNCName(last) else {
                throw Failure.unsupportedExpression(value)
            }
            local = last
            if parts.count == 2 {
                guard let uri = prefixes[parts[0]] else { throw Failure.unknownPrefix(parts[0]) }
                namespace = uri
            } else {
                namespace = nil
            }
        }

        func matches(_ element: PublicationXML.Element) -> Bool {
            (local == "*" || element.localName == local) && (namespace == nil || element.namespace == namespace)
        }

        func attributes(_ element: PublicationXML.Element) -> [String] {
            element.attributes.keys.filter { key in
                guard key != "xmlns", !key.hasPrefix("xmlns:") else { return false }
                let parts = key.split(separator: ":")
                guard local == "*" || parts.last.map(String.init) == local else { return false }
                guard let namespace else { return local == "*" || parts.count == 1 }
                guard parts.count == 2 else { return false }
                let prefix = String(parts[0])
                return (prefix == "xml" ? PublicationXPath.namespaces["xml"] : element.namespaceURI(forPrefix: prefix))
                    == namespace
            }.sorted()
        }
    }

    private enum Predicate: Sendable {
        case position(Int)
        case last
        case attribute(Name, String?)
        case contains(Name, String)
        case localName(String)
    }
    private struct Step: Sendable {
        let descendant: Bool
        let name: Name
        let predicates: [Predicate]
    }
    private enum Output: Sendable {
        case element
        case attribute(Name, Bool)
        case text(Bool)
    }
    private let steps: [Step]
    private let output: Output

    /// Compile once and reuse across documents. Prefixes override the built-in namespace table.
    public init(_ expression: String, namespaces: [String: String] = [:]) throws {
        let prefixes = Self.namespaces.merging(namespaces) { _, value in value }
        let error = Failure.unsupportedExpression(expression)
        var input = expression.trimmingCharacters(in: .whitespacesAndNewlines)[...]
        if input.hasPrefix("./") { input = input.dropFirst() }
        var steps: [Step] = []
        var output = Output.element
        while !input.isEmpty {
            let descendant = input.hasPrefix("//")
            if input.first == "/" { input = input.dropFirst(descendant ? 2 : 1) }
            let token = input.prefix { $0 != "/" && $0 != "[" }
            input = input.dropFirst(token.count)
            if token.hasPrefix("@") || token == "text()" {
                guard input.isEmpty else { throw error }
                output =
                    token == "text()"
                    ? .text(descendant) : .attribute(try Name(String(token.dropFirst()), prefixes), descendant)
                break
            }
            let name = try Name(String(token), prefixes)
            var predicates: [Predicate] = []
            while input.first == "[" {
                input = input.dropFirst()
                var quote: Character?
                guard
                    let end = input.firstIndex(where: { c in
                        if let q = quote {
                            if c == q { quote = nil }
                        } else if c == "'" || c == "\"" {
                            quote = c
                        } else if c == "]" {
                            return true
                        }
                        return false
                    })
                else { throw error }
                let body = input[..<end].trimmingCharacters(in: .whitespacesAndNewlines)
                input = input[input.index(after: end)...]
                func literal(_ raw: Substring) throws -> String {
                    let s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard s.count >= 2, let first = s.first, first == "'" || first == "\"", s.last == first,
                        !s.dropFirst().dropLast().contains(first)
                    else { throw error }
                    return String(s.dropFirst().dropLast())
                }
                if let n = Int(body), n > 0 {
                    predicates.append(.position(n))
                } else if body == "last()" {
                    predicates.append(.last)
                } else if body.hasPrefix("contains("), body.last == ")" {
                    let args = body.dropFirst(9).dropLast().split(separator: ",", maxSplits: 1)
                    guard args.count == 2 else { throw error }
                    let key = args[0].trimmingCharacters(in: .whitespaces)
                    guard key.first == "@" else { throw error }
                    predicates.append(.contains(try Name(String(key.dropFirst()), prefixes), try literal(args[1])))
                } else {
                    let pair = body.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
                    let key = pair[0].trimmingCharacters(in: .whitespaces)
                    let value = pair.count == 2 ? try literal(pair[1]) : nil
                    if key == "local-name()", let value {
                        predicates.append(.localName(value))
                    } else if key.hasPrefix("@") {
                        predicates.append(.attribute(try Name(String(key.dropFirst()), prefixes), value))
                    } else {
                        throw error
                    }
                }
            }
            guard input.isEmpty || input.first == "/" else { throw error }
            steps.append(Step(descendant: descendant, name: name, predicates: predicates))
        }
        if steps.isEmpty, case .element = output { throw error }
        self.steps = steps
        self.output = output
    }

    package func evaluate(_ root: PublicationXML.Element) -> [Match] {
        typealias Element = PublicationXML.Element
        var context = [Element]()
        for (index, step) in steps.enumerated() {
            var next = [Element]()
            let selected = Set(context.map(ObjectIdentifier.init))
            func visit(_ parent: Element?, inherited: Bool) {
                let active = inherited || (parent.map { selected.contains(ObjectIdentifier($0)) } ?? (index == 0))
                let children = parent?.elements ?? [root]
                var group = active ? children.filter(step.name.matches) : []
                for predicate in step.predicates where !group.isEmpty {
                    switch predicate {
                    case let .position(n): group = n <= group.count ? [group[n - 1]] : []
                    case .last: group = Array(group.suffix(1))
                    case let .localName(name): group = group.filter { $0.localName == name }
                    case let .attribute(name, value):
                        group = group.filter { el in
                            name.attributes(el).contains { value == nil || el.attributes[$0] == value }
                        }
                    case let .contains(name, value):
                        group = group.filter { el in
                            name.attributes(el).contains { el.attributes[$0]?.contains(value) == true }
                        }
                    }
                }
                var matched = group[...]
                for child in children {
                    if matched.first === child {
                        next.append(child)
                        matched = matched.dropFirst()
                    }
                    if step.descendant || index > 0 { visit(child, inherited: step.descendant && active) }
                }
            }
            visit(nil, inherited: false)
            context = next
            if context.isEmpty { return [] }
        }
        if case .element = output {
            return context.map {
                Match(kind: .element, name: $0.qualifiedName, value: $0.text, attributes: $0.attributes)
            }
        }
        let selected = Set(context.map(ObjectIdentifier.init))
        var result: [Match] = []
        func emit(_ element: Element, inherited: Bool) {
            let direct = selected.contains(ObjectIdentifier(element)) || (steps.isEmpty && element === root)
            let descend: Bool
            switch output {
            case .element: return
            case let .attribute(name, deep):
                descend = deep && (direct || inherited)
                if direct || inherited {
                    for key in name.attributes(element) {
                        result.append(
                            .init(kind: .attribute, name: key, value: element.attributes[key] ?? "", attributes: [:])
                        )
                    }
                }
            case let .text(deep): descend = deep && (direct || inherited)
            }
            var buffer = ""
            func flush() {
                if !buffer.isEmpty {
                    result.append(.init(kind: .text, name: "#text", value: buffer, attributes: [:]))
                    buffer = ""
                }
            }
            for child in element.children {
                if case .text = output, direct || inherited, case let .text(text) = child {
                    buffer += text
                } else {
                    flush()
                    if case let .element(nested) = child { emit(nested, inherited: descend) }
                }
            }
            flush()
        }
        emit(root, inherited: false)
        return result
    }
}
