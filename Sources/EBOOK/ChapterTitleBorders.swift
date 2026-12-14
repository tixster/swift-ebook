import EBOOKCore
import Foundation

/// Resolve the simple h1 rules emitted by BookTheme, in each document's link order.
struct ChapterTitleBorders {
    private var sheets: [String: Bool] = [:]

    init(_ book: EBOOK) {
        for resource in book.resources where resource.mediaType == .css {
            guard case let .file(path, data) = resource.source else { continue }
            sheets[path] = Self.border(in: String(decoding: data, as: UTF8.self))
        }
    }

    private static func border(in css: String) -> Bool? {
        var result: Bool?
        for rule in css.split(separator: "}") {
            let parts = rule.split(separator: "{", maxSplits: 1)
            guard parts.count == 2, parts[0].trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == "h1"
            else { continue }
            result = BookStyle(String(parts[1])).visibleBottomBorder ?? result
        }
        return result
    }

    func applies(to document: EBOOK.Document) -> Bool {
        guard let first = document.content.first(where: { $0.element != nil || !$0.text.allSatisfy(\.isWhitespace) }),
            let heading = first.element, heading.tag == .h1
        else { return false }
        if let inline = heading.inlineStyle.visibleBottomBorder { return inline }
        for link in (document.root[child: .head]?.elements ?? []).reversed() {
            if link.tag == .style, let border = Self.border(in: link.text) { return border }
            guard link.localName == "link", link.attributes["rel"] == "stylesheet",
                let href = link.attributes["href"],
                case let .local(path, _) = PublicationURL.linkDestination(href, relativeTo: document.path),
                let border = sheets[path]
            else { continue }
            return border
        }
        return false
    }
}
