import EBOOKCore
import Foundation

enum FB2LinkValidator {
    private static let xlink = XMLNamespace.xlink

    static func fragment(from href: String) -> String? {
        guard href.hasPrefix("#"), let id = href.dropFirst().removingPercentEncoding, !id.isEmpty else { return nil }
        return id
    }

    static func validate(_ root: PublicationXML.Element, change: FB2BlockReplacement? = nil) -> [LinkDiagnostic] {
        var ids: Set<[UInt8]> = []
        var links: [(path: String, href: String)] = []
        var path = [root.localName]

        func visit(_ element: PublicationXML.Element, path: inout [String]) {
            if let id = element.attributes[.id] ?? element.attributes[.xmlID] {
                ids.insert(Array(id.utf8))
            }
            if element.matches(.a, in: FB2TextMarkup.namespace),
                let href = element.attribute(.href, in: xlink), href.hasPrefix("#")
            {
                links.append(("/" + path.joined(separator: "/"), href))
            }
            var counts: [String: Int] = [:]
            for child in element.elements {
                counts[child.localName, default: 0] += 1
                path.append("\(child.localName)[\(counts[child.localName, default: 0])]")
                visit(change?.applying(to: child) ?? child, path: &path)
                path.removeLast()
            }
        }

        visit(root, path: &path)
        return links.compactMap { link in
            guard let fragment = fragment(from: link.href) else {
                return LinkDiagnostic(code: .invalidReference, source: link.path, href: link.href)
            }
            guard !ids.contains(Array(fragment.utf8)) else { return nil }
            return LinkDiagnostic(code: .missingAnchor, source: link.path, href: link.href, target: "#\(fragment)")
        }
    }
}
