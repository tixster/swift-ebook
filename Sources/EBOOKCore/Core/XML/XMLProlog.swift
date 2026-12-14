#if canImport(FoundationEssentials)
    import FoundationEssentials
#else
    import Foundation
#endif

/// Reject entity declarations before XML2 parses the DTD, while allowing legacy external DOCTYPEs.
enum XMLProlog {
    static func inspect(_ data: Data) throws -> Range<Int>? {
        let bytes = data.span
        var scanner = Scanner(bytes)
        if scanner.findEntityDeclaration(in: bytes) {
            let location = scanner.location(in: bytes)
            throw PublicationXML.ParseError(line: location.line, column: location.column, isEntityDeclaration: true)
        }
        return scanner.doctype
    }

    private struct Scanner {
        let width: Int
        let firstByte: Int
        let asciiByte: Int
        var offset: Int
        var doctype: Range<Int>?

        init(_ bytes: Span<UInt8>) {
            let first = bytes.count > 0 ? bytes[0] : nil
            let second = bytes.count > 1 ? bytes[1] : nil
            let third = bytes.count > 2 ? bytes[2] : nil
            let fourth = bytes.count > 3 ? bytes[3] : nil
            switch (first, second, third, fourth) {
            case (0x00, 0x00, 0xFE, 0xFF): (width, firstByte, asciiByte) = (4, 4, 3)
            case (0xFF, 0xFE, 0x00, 0x00): (width, firstByte, asciiByte) = (4, 4, 0)
            case (0x00, 0x00, 0x00, 0x3C): (width, firstByte, asciiByte) = (4, 0, 3)
            case (0x3C, 0x00, 0x00, 0x00): (width, firstByte, asciiByte) = (4, 0, 0)
            case (0x00, 0x3C, 0x00, _): (width, firstByte, asciiByte) = (2, 0, 1)
            case (0x3C, 0x00, _, 0x00): (width, firstByte, asciiByte) = (2, 0, 0)
            case (0xFE, 0xFF, _, _): (width, firstByte, asciiByte) = (2, 2, 1)
            case (0xFF, 0xFE, _, _): (width, firstByte, asciiByte) = (2, 2, 0)
            case (0xEF, 0xBB, 0xBF, _): (width, firstByte, asciiByte) = (1, 3, 0)
            default: (width, firstByte, asciiByte) = (1, 0, 0)
            }
            offset = firstByte
        }

        // Returns a non-ASCII sentinel for code units that cannot start a markup token.
        func byte(at start: Int, in bytes: Span<UInt8>) -> UInt8? {
            guard start + width <= bytes.count else { return nil }
            for index in 0..<width where index != asciiByte && bytes[start + index] != 0 { return 0xFF }
            return bytes[start + asciiByte]
        }

        func matches(_ token: String, in bytes: Span<UInt8>) -> Bool {
            for (index, value) in token.utf8.enumerated() where byte(at: offset + index * width, in: bytes) != value {
                return false
            }
            return true
        }

        mutating func consume(_ token: String, in bytes: Span<UInt8>) -> Bool {
            guard matches(token, in: bytes) else { return false }
            offset += token.utf8.count * width
            return true
        }

        mutating func skip(through end: String, in bytes: Span<UInt8>) {
            while byte(at: offset, in: bytes) != nil, !consume(end, in: bytes) { offset += width }
        }

        mutating func skipQuoted(_ quote: UInt8, in bytes: Span<UInt8>) {
            offset += width
            while let value = byte(at: offset, in: bytes) {
                offset += width
                if value == quote { return }
            }
        }

        mutating func findEntityDeclaration(in bytes: Span<UInt8>) -> Bool {
            while let value = byte(at: offset, in: bytes) {
                switch value {
                case 0x09, 0x0A, 0x0D, 0x20: offset += width
                default:
                    if consume("<!--", in: bytes) {
                        skip(through: "-->", in: bytes)
                    } else if consume("<?", in: bytes) {
                        skip(through: "?>", in: bytes)
                    } else if consume("<!DOCTYPE", in: bytes) {
                        let start = offset - "<!DOCTYPE".utf8.count * width
                        if findEntityInDoctype(in: bytes) { return true }
                        if consume(">", in: bytes) { doctype = start..<offset }
                        return false
                    } else {
                        return false
                    }
                }
            }
            return false
        }

        mutating func findEntityInDoctype(in bytes: Span<UInt8>) -> Bool {
            var inSubset = false
            while let value = byte(at: offset, in: bytes) {
                if inSubset {
                    if value == 0x5D { inSubset = false }  // ]
                    if matches("<!ENTITY", in: bytes) { return true }
                    if consume("<!--", in: bytes) {
                        skip(through: "-->", in: bytes)
                        continue
                    }
                    if consume("<?", in: bytes) {
                        skip(through: "?>", in: bytes)
                        continue
                    }
                } else {
                    if value == 0x3E { return false }  // >
                    if value == 0x5B { inSubset = true }  // [
                }
                if value == 0x22 || value == 0x27 { skipQuoted(value, in: bytes) } else { offset += width }
            }
            return false
        }

        func location(in bytes: Span<UInt8>) -> (line: Int, column: Int) {
            var line = 1
            var column = 1
            var previous: UInt8?
            for index in stride(from: firstByte, to: offset, by: width) {
                let value = byte(at: index, in: bytes)
                switch value {
                case 0x0D:
                    line += 1
                    column = 1
                case 0x0A:
                    if previous != 0x0D { line += 1 }
                    column = 1
                default: column += 1
                }
                previous = value
            }
            return (line, column)
        }
    }
}
