import EBOOKCore
import Foundation

enum FB2BlockValidation {
    private typealias Element = PublicationXML.Element
    private typealias Diagnostic = FB2.Diagnostic

    static func diagnostics(in root: PublicationXML.Element, change: FB2BlockReplacement? = nil) -> [FB2.Diagnostic] {
        var diagnostics: [Diagnostic] = []
        // Swift strings compare canonically equivalent spellings as equal. XML IDs use exact characters.
        var identifiers: [[UInt8]: Bool] = [:]
        func visit(_ element: Element, parent: String?, path: String) {
            let isBinary = parent == "FictionBook" && element.matches(.binary, in: FB2TextMarkup.namespace)
            let attributes = element.attributes
            for attribute in MarkupAttribute.identifiers {
                guard let id = attributes[attribute],
                    element.namespace == FB2TextMarkup.namespace || attribute == .xmlID
                else { continue }
                let indexedBinaryID = isBinary && attribute == .id
                let normalized = FB2BlockMarkup.trimXMLWhitespace(id)
                guard !normalized.isEmpty else { continue }
                let key = Array(normalized.utf8)
                if let previousIsBinary = identifiers[key] {
                    if indexedBinaryID && previousIsBinary {
                        diagnostics.append(.init(code: .duplicateBinaryID, path: path, reference: id))
                    } else {
                        diagnostics.append(
                            .init(code: .duplicateContentID, path: "\(path)/@\(attribute)", reference: id)
                        )
                    }
                } else {
                    identifiers[key] = indexedBinaryID
                }
            }
            guard element.namespace == FB2TextMarkup.namespace, !isBinary else { return }
            let name = element.localName
            if let groups = groups(for: name, parent: parent), !matches(groups, in: element) {
                diagnostics.append(.init(code: .invalidBlockStructure, path: path, reference: nil))
            }
            for attribute in invalidAttributes(of: element, parent: parent) {
                diagnostics.append(
                    .init(
                        code: .invalidBlockAttribute,
                        path: "\(path)/@\(attribute)",
                        reference: element.attributes[attribute]
                    )
                )
            }
            var indices: [String: Int] = [:]
            for child in element.elements {
                indices[child.localName, default: 0] += 1
                visit(
                    change?.applying(to: child) ?? child,
                    parent: name,
                    path: "\(path)/\(child.localName)[\(indices[child.localName, default: 0])]"
                )
            }
        }
        visit(root, parent: nil, path: "/FictionBook")
        return diagnostics
    }

    private struct Group {
        let names: Set<MarkupTag>
        let minimum: Int
        let maximum: Int?

        init(_ names: Set<MarkupTag>, minimum: Int = 0, maximum: Int? = nil) {
            self.names = names
            self.minimum = minimum
            self.maximum = maximum
        }
    }

    private static func groups(for name: String, parent: String?) -> [Group]? {
        switch MarkupTag(rawValue: name) {
        case .poem:
            [
                .init([.title], maximum: 1), .init([.epigraph]), .init([.subtitle, .stanza], minimum: 1),
                .init([.textAuthor]), .init([.date], maximum: 1),
            ]
        case .stanza:
            [
                .init([.title], maximum: 1), .init([.subtitle], maximum: 1), .init([.v], minimum: 1),
            ]
        case .cite: [.init([.p, .poem, .subtitle, .table, .emptyLine]), .init([.textAuthor])]
        case .epigraph: [.init([.p, .poem, .cite, .emptyLine]), .init([.textAuthor])]
        case .table: [.init([.tr], minimum: 1)]
        case .tr: [.init([.td, .th], minimum: 1)]
        case .title where [.body, .section, .poem, .stanza].contains(MarkupTag(rawValue: parent ?? "")):
            [.init([.p, .emptyLine])]
        case .annotation, .history: [.init([.p, .poem, .cite, .subtitle, .table, .emptyLine])]
        default: nil
        }
    }

    private static func matches(_ groups: [Group], in element: Element) -> Bool {
        if element.children.contains(where: { node in
            guard case let .text(text) = node else { return false }
            return !FB2BlockMarkup.trimXMLWhitespace(text).isEmpty
        }) {
            return false
        }
        var children = element.elements[...]
        for group in groups {
            // Use the namespace as well as the local name when matching a child.
            let matching = children.prefix { child in
                child.namespace == FB2TextMarkup.namespace && group.names.contains(child.tag)
            }
            guard matching.count >= group.minimum, group.maximum.map({ matching.count <= $0 }) ?? true else {
                return false
            }
            children = children.dropFirst(matching.count)
        }
        return children.isEmpty
    }

    private static func invalidAttributes(of element: Element, parent: String?) -> [String] {
        let attributes = element.attributes
        switch element.tag {
        case .stylesheet where parent == "FictionBook":
            return attributes[.type] == nil ? ["type"] : []
        case .tr, .th, .td:
            var invalid: [String] = []
            if let value = attributes[.align], FB2BlockMarkup.alignment(value) == nil { invalid.append("align") }
            if let value = attributes[.valign], FB2BlockMarkup.verticalAlignment(value) == nil {
                invalid.append("valign")
            }
            for key in ["colspan", "rowspan"] {
                if let value = attributes[key], FB2.Table.Span(rawValue: value) == nil { invalid.append(key) }
            }
            return invalid
        case .date where parent == "poem":
            if let value = attributes[.value], !isDate(value) { return ["value"] }
            return []
        default:
            return []
        }
    }

    // XSD 1.0 allows signed years of arbitrary length and an optional time zone.
    private static let datePattern = try? NSRegularExpression(
        pattern:
            #"\A(-?)([0-9]{4}|[1-9][0-9]{4,})-([0-9]{2})-([0-9]{2})(?:Z|[+-](?:(?:0[0-9]|1[0-3]):[0-5][0-9]|14:00))?\z"#
    )

    static func isDate(_ rawValue: String) -> Bool {
        let value = FB2BlockMarkup.trimXMLWhitespace(rawValue)
        guard let match = datePattern?.firstMatch(in: value, range: NSRange(value.startIndex..., in: value)),
            let year = Range(match.range(at: 2), in: value), let month = Range(match.range(at: 3), in: value),
            let day = Range(match.range(at: 4), in: value), let monthNumber = Int(value[month]),
            let dayNumber = Int(value[day]), (1...12).contains(monthNumber), value[year] != "0000"
        else { return false }
        let remainder = value[year].utf8.reduce(0) { ($0 * 10 + Int($1) - 48) % 400 }
        let leap = remainder % 4 == 0 && (remainder % 100 != 0 || remainder == 0)
        let days = [31, leap ? 29 : 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31]
        return (1...days[monthNumber - 1]).contains(dayNumber)
    }
}
