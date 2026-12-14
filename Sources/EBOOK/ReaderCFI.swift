import EPUB
import Foundation

extension EBOOK.Reader {
    public enum CFIError: Error { case unsupportedLocation }

    /// Numeric EPUB CFI point in a text node. Synthetic line breaks and alt text have no text position.
    public func epubCFI(for locator: BookLocator) throws -> String {
        guard format == .epub, case let .epub(book) = source,
            let spine = book.cfiSpinePaths()[locator.chapterID]
        else { throw CFIError.unsupportedLocation }
        let (chapter, offset) = try resolve(locator)
        let projection = DocumentText(chapter.root, tracking: true)
        for segment in projection.segments
        where segment.output.location <= offset && offset <= NSMaxRange(segment.output) {
            guard let (path, base) = chapter.root.cfiTextPath(segment.path) else { continue }
            let delta = offset == NSMaxRange(segment.output) ? segment.source.length : offset - segment.output.location
            return "epubcfi(\(spine)\(path):\(base + segment.source.location + delta))"
        }
        throw CFIError.unsupportedLocation
    }

    /// Resolve a numeric point without assertions, ranges, or spatial and temporal offsets.
    public func locator(epubCFI value: String) throws -> BookLocator {
        guard format == .epub, case let .epub(book) = source, value.hasPrefix("epubcfi("), value.hasSuffix(")"),
            let (id, spine) = book.cfiSpinePaths().first(where: { value.dropFirst(8).hasPrefix($0.value) })
        else { throw CFIError.unsupportedLocation }
        let parts = value.dropFirst(8 + spine.count).dropLast().split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count == 2, let point = Int(parts[1]), point >= 0 else { throw CFIError.unsupportedLocation }
        let chapter = try chapter(id: id)
        let targets = chapter.root.cfiTextNodes(parts[0])
        guard !targets.isEmpty else { throw CFIError.unsupportedLocation }
        let projection = DocumentText(chapter.root, tracking: true)
        for segment in projection.segments {
            guard let base = targets[segment.path],
                point >= base + segment.source.location, point <= base + NSMaxRange(segment.source)
            else { continue }
            let delta = min(segment.output.length, point - base - segment.source.location)
            let locator = BookLocator(chapterID: id, textOffset: segment.output.location + delta)
            _ = try resolve(locator)
            return locator
        }
        throw CFIError.unsupportedLocation
    }
}

extension EBOOK.Element {
    /// Follow element steps once. XML comments can split one logical character sequence.
    fileprivate func cfiTextNodes(_ path: Substring) -> [[Int]: Int] {
        guard path.first == "/" else { return [:] }
        let steps = path.dropFirst().split(separator: "/", omittingEmptySubsequences: false)
        guard let last = steps.last, let terminal = Int(last), terminal > 0, !terminal.isMultiple(of: 2) else {
            return [:]
        }
        var element = self
        var indices: [Int] = []
        for component in steps.dropLast() {
            guard let step = Int(component), step > 0, step.isMultiple(of: 2) else { return [:] }
            var remaining = step / 2
            for (index, node) in element.children.enumerated() {
                guard let child = node.element else { continue }
                remaining -= 1
                if remaining == 0 {
                    indices.append(index)
                    element = child
                    break
                }
            }
            guard remaining == 0 else { return [:] }
        }
        var result: [[Int]: Int] = [:]
        var step = 1
        var base = 0
        for (index, node) in element.children.enumerated() {
            if node.element != nil { step += 2 }
            if step > terminal { break }
            if step == terminal, case let .text(text) = node {
                result[indices + [index]] = base
                base += text.utf16.count
            }
        }
        return result
    }

    fileprivate func cfiTextPath(_ indices: [Int]) -> (String, Int)? {
        var path = ""
        var element = self
        for index in indices {
            var count = 0
            var offset = 0
            for node in element.children.prefix(index) {
                switch node {
                case .element:
                    count += 1
                    offset = 0
                case let .text(text): offset += text.utf16.count
                default: break
                }
            }
            switch element.children[index] {
            case let .element(child):
                path += "/\(2 * (count + 1))"
                element = child
            case .text: return (path + "/\(2 * count + 1)", offset)
            default: return nil
            }
        }
        return nil
    }
}
