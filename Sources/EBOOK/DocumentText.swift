import EBOOKCore
import Foundation

/// One projection for rendering, matching and mapping edits back to the original XML nodes.
struct DocumentText {
    struct Segment {
        let path: [Int]
        let source: NSRange
        let output: NSRange
    }

    private(set) var value = ""
    private(set) var segments: [Segment] = []
    private(set) var paragraphs = 0
    private(set) var illustrations = 0

    private(set) var fragmentOffset: Int?

    init(_ root: EBOOK.Element, tracking: Bool = false, fragment: String? = nil) {
        var awaitingText = false
        var path: [Int] = []
        var offset = 0
        var lineBreak = false
        var cellBreak = false
        var space = false
        var blanks: [Segment] = []

        func boundary() {
            lineBreak = offset > 0
            cellBreak = false
            space = false
            blanks.removeAll(keepingCapacity: true)
        }

        func append(_ text: String) {
            var start = text.startIndex
            var sourceOffset = 0
            while start < text.endIndex {
                let whitespace = text[start].isWhitespace
                var end = text.index(after: start)
                while end < text.endIndex && text[end].isWhitespace == whitespace { text.formIndex(after: &end) }
                let part = text[start..<end]
                let length = part.utf16.count
                if whitespace {
                    if offset > 0 && !lineBreak && !cellBreak {
                        space = true
                        if tracking {
                            blanks.append(
                                .init(
                                    path: path,
                                    source: NSRange(location: sourceOffset, length: length),
                                    output: NSRange(location: offset, length: 1)
                                )
                            )
                        }
                    }
                } else {
                    if lineBreak || cellBreak || space {
                        value.append(lineBreak ? "\n" : " ")
                        if tracking {
                            segments += blanks
                            blanks.removeAll(keepingCapacity: true)
                        }
                        offset += 1
                        lineBreak = false
                        cellBreak = false
                        space = false
                    }
                    if tracking {
                        segments.append(
                            .init(
                                path: path,
                                source: NSRange(location: sourceOffset, length: length),
                                output: NSRange(location: offset, length: length)
                            )
                        )
                    }
                    if awaitingText {
                        fragmentOffset = offset
                        awaitingText = false
                    }
                    value.append(contentsOf: part)
                    offset += length
                }
                start = end
                sourceOffset += length
            }
        }

        func visit(_ element: EBOOK.Element) {
            if let fragment, fragmentOffset == nil,
                element.attributes["id"] == fragment || element.attributes["xml:id"] == fragment
            {
                fragmentOffset = offset
                awaitingText = true
            }
            guard element.attributes[.hidden] == nil, element.attributes[.ariaHidden] != "true" else { return }
            let name = MarkupTag(rawValue: element.localName.lowercased())
            if name.excludesText && !(name == .style && element.attributes[.name] != nil) { return }
            if name == .img || name == .image {
                illustrations += 1
                append(element.attributes[.alt] ?? "")
                return
            }
            if name == .br || name == .hr || name == .emptyLine {
                boundary()
                return
            }
            let block = name.breaksText
            if name == .p { paragraphs += 1 }
            if block { boundary() }
            for (index, node) in element.children.enumerated() {
                if tracking { path.append(index) }
                switch node {
                case let .element(child): visit(child)
                case let .text(text): append(text)
                case .comment, .processingInstruction: break
                }
                if tracking { path.removeLast() }
            }
            if block { boundary() }
            if (name == .td || name == .th) && offset > 0 && !lineBreak {
                cellBreak = true
                blanks.removeAll(keepingCapacity: true)
            }
        }
        if let index = root.children.firstIndex(where: { $0.element?.tag == .body }),
            let body = root.children[index].element
        {
            path = [index]
            visit(body)
        } else {
            visit(root)
        }
    }
}
