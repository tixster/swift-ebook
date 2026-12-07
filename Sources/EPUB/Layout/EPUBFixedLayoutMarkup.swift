import EBOOKCore
import Foundation

enum EPUBFixedLayoutMarkup {
    typealias Element = PublicationXML.Element
    typealias Dimension = EPUB.XHTMLViewport.Dimension

    enum Problem: Error {
        case missingDimensions
        case invalidDimensions
    }

    static func read(_ root: Element, mediaType: String) throws -> EPUB.FixedLayoutDimensions {
        if mediaType == MediaType.xhtml { return .xhtml(try viewport(in: root)) }
        return .svg(try viewBox(in: root))
    }

    static func viewportContent(_ viewport: EPUB.XHTMLViewport) throws -> String {
        let width = try viewportValue(viewport.width, keyword: "device-width")
        let height = try viewportValue(viewport.height, keyword: "device-height")
        return "width=\(width),height=\(height)"
    }

    private static func viewportValue(_ dimension: Dimension, keyword: String) throws -> String {
        switch dimension {
        case .device:
            return keyword
        case .pixels(let pixels):
            guard pixels.isFinite, pixels > 0 else { throw Problem.invalidDimensions }
            let value = String(pixels)
            guard value.contains("e") else { return value }

            // The viewport syntax uses decimal numbers without scientific notation.
            let formatter = NumberFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.usesGroupingSeparator = false
            formatter.usesSignificantDigits = true
            formatter.maximumSignificantDigits = 17
            guard let decimal = formatter.string(from: NSNumber(value: pixels)), Double(decimal) == pixels else {
                throw Problem.invalidDimensions
            }
            return decimal
        }
    }

    private static func viewport(in root: Element) throws -> EPUB.XHTMLViewport {
        let namespace = XHTMLTextMarkup.namespace
        guard root.matches("html", in: namespace) else { throw Problem.invalidDimensions }
        let meta = root.first("head", in: namespace)?.all("meta", in: namespace).first { element in
            element.attributes["name"]?.utf8.split(whereSeparator: isSpace)
                .map { String(decoding: $0, as: UTF8.self) } == ["viewport"]
        }
        guard let meta else { throw Problem.missingDimensions }
        guard let content = meta.attributes["content"] else { throw Problem.missingDimensions }
        let fields = try viewportFields(in: content)
        guard let width = fields["width"], let height = fields["height"] else {
            throw Problem.missingDimensions
        }
        return EPUB.XHTMLViewport(
            width: try dimension(width, keyword: "device-width"),
            height: try dimension(height, keyword: "device-height")
        )
    }

    private static func viewportFields(in content: String) throws -> [String: String] {
        var remaining = content.utf8.drop(while: isSpace)
        var fields: [String: String] = [:]
        var dimensions: Set<String> = []
        while !remaining.isEmpty {
            let key = remaining.prefix(while: isFieldCharacter)
            guard !key.isEmpty else { throw Problem.invalidDimensions }
            let name = String(decoding: key, as: UTF8.self)
            remaining = remaining.dropFirst(key.count)
            let afterSpace = remaining.drop(while: isSpace)
            let isDimension = name == "width" || name == "height"
            if isDimension && !dimensions.insert(name).inserted { throw Problem.invalidDimensions }
            if afterSpace.first == 61 {
                remaining = afterSpace.dropFirst().drop(while: isSpace)
                let value = remaining.prefix(while: isFieldCharacter)
                guard !value.isEmpty else { throw Problem.invalidDimensions }
                if isDimension { fields[name] = String(decoding: value, as: UTF8.self) }
                remaining = remaining.dropFirst(value.count)
            }
            if remaining.isEmpty { break }
            if remaining.allSatisfy(isSpace) { break }
            guard let separator = remaining.first, isSeparator(separator) else { throw Problem.invalidDimensions }
            remaining = remaining.drop(while: isSeparator)
            guard !remaining.isEmpty else { throw Problem.invalidDimensions }
        }
        return fields
    }

    private static func isSpace(_ byte: UInt8) -> Bool { byte == 32 || byte == 9 || byte == 10 || byte == 13 }
    private static func isSeparator(_ byte: UInt8) -> Bool { byte == 44 || byte == 59 || isSpace(byte) }
    private static func isFieldCharacter(_ byte: UInt8) -> Bool { byte != 61 && !isSeparator(byte) }

    private static let cssNumber = try? NSRegularExpression(pattern: #"\A[+-]?(?:[0-9]+|[0-9]*\.[0-9]+)\z"#)

    private static func dimension(_ value: String, keyword: String) throws -> Dimension {
        if value == keyword { return .device }
        guard cssNumber?.firstMatch(in: value, range: NSRange(value.startIndex..., in: value)) != nil,
            let offset = Double(value), offset.isFinite, offset > 0
        else { throw Problem.invalidDimensions }
        return .pixels(offset)
    }

    private static let viewBoxPattern: NSRegularExpression? = {
        let number = #"([+-]?(?:[0-9]+(?:\.[0-9]*)?|\.[0-9]+)(?:[eE][+-]?[0-9]+)?)"#
        let space = #"[ \t\r\n]"#
        let separator = "(?:\(space)*,\(space)*|\(space)+)"
        let coordinates = Array(repeating: number, count: 4).joined(separator: separator)
        return try? NSRegularExpression(pattern: "\\A\(space)*\(coordinates)\(space)*\\z")
    }()

    private static func viewBox(in root: Element) throws -> EPUB.SVGViewBox {
        guard root.matches("svg", in: XMLNamespace.svg) else { throw Problem.invalidDimensions }
        guard let value = root.attributes["viewBox"] else { throw Problem.missingDimensions }
        guard let match = viewBoxPattern?.firstMatch(in: value, range: NSRange(value.startIndex..., in: value)) else {
            throw Problem.invalidDimensions
        }
        let coordinates = (1...4).compactMap { index in
            Range(match.range(at: index), in: value).flatMap { Double(value[$0]) }
        }
        guard coordinates.count == 4, coordinates.allSatisfy(\.isFinite), coordinates[2] >= 0, coordinates[3] >= 0
        else {
            throw Problem.invalidDimensions
        }
        return EPUB.SVGViewBox(
            minX: coordinates[0],
            minY: coordinates[1],
            width: coordinates[2],
            height: coordinates[3]
        )
    }
}
