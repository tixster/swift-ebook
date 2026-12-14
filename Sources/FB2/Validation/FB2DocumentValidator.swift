import EBOOKCore
import Foundation

/// Block replacements always preserve the element kind and its position among siblings.
struct FB2BlockReplacement {
    let original: PublicationXML.Element
    let replacement: PublicationXML.Element

    func applying(to element: PublicationXML.Element) -> PublicationXML.Element {
        element == original ? replacement : element
    }
}

enum FB2DocumentValidator {
    static func indexBinaries(
        in root: PublicationXML.Element,
        validating: Bool = true
    ) -> (binaries: [[UInt8]: PublicationXML.Element], diagnostics: [FB2.Diagnostic]) {
        var binaries: [[UInt8]: PublicationXML.Element] = [:]
        var diagnostics: [FB2.Diagnostic] = []
        for (index, binary) in root.all(.binary).enumerated() {
            let path = "/FictionBook/binary[\(index + 1)]"
            let id = binary.attributes[.id]
            if let id, !id.isEmpty, binaries[Array(id.utf8)] == nil {
                binaries[Array(id.utf8)] = binary
            }
            if validating,
                id?.isEmpty != false || binary.attributes[.contentType] == nil
                    || !streamBinary(binary, consume: { _ in })
            {
                diagnostics.append(FB2.Diagnostic(code: .invalidBinary, path: path, reference: id))
            }
        }
        return (binaries, diagnostics)
    }

    static func validate(
        _ root: PublicationXML.Element,
        binaryIDs: Set<[UInt8]>,
        change: FB2BlockReplacement? = nil
    ) -> [FB2.Diagnostic] {
        var diagnostics: [FB2.Diagnostic] = []
        let description = root.first("description")
        let titleInfo = description?.first("title-info")
        let documentInfo = description?.first("document-info")
        let required: [(parent: PublicationXML.Element?, name: String, parentPath: String)] = [
            (root, "description", "/FictionBook"),
            (root, "body", "/FictionBook"),
            (description, "title-info", "/FictionBook/description"),
            (description, "document-info", "/FictionBook/description"),
            (titleInfo, "genre", "/FictionBook/description/title-info"),
            (titleInfo, "author", "/FictionBook/description/title-info"),
            (titleInfo, "book-title", "/FictionBook/description/title-info"),
            (titleInfo, "lang", "/FictionBook/description/title-info"),
            (documentInfo, "author", "/FictionBook/description/document-info"),
            (documentInfo, "date", "/FictionBook/description/document-info"),
            (documentInfo, "id", "/FictionBook/description/document-info"),
            (documentInfo, "version", "/FictionBook/description/document-info"),
        ]
        for (parent, name, path) in required {
            if let parent, parent.first(name) == nil {
                diagnostics.append(FB2.Diagnostic(code: .missingElement, path: "\(path)/\(name)", reference: nil))
            }
        }
        let titles = titleInfo?.all("book-title") ?? []
        if titles.count > 1 || titles.contains(where: { !$0.elements.isEmpty }) {
            diagnostics.append(
                FB2.Diagnostic(
                    code: .invalidTitle,
                    path: "/FictionBook/description/title-info/book-title",
                    reference: nil
                )
            )
        }
        for (index, image) in images(in: root, change: change).enumerated() {
            let path = "(/FictionBook//image)[\(index + 1)]"
            guard let link = image.link else { continue }
            if link.hasPrefix("#") {
                let fragment = String(link.dropFirst())
                if !binaryIDs.contains(Array((fragment.removingPercentEncoding ?? fragment).utf8)) {
                    diagnostics.append(FB2.Diagnostic(code: .unresolvedImage, path: path, reference: link))
                }
            }
        }
        return diagnostics + FB2BlockValidation.diagnostics(in: root, change: change)
    }

    static func images(
        in element: PublicationXML.Element,
        change: FB2BlockReplacement? = nil
    ) -> [PublicationXML.Element] {
        if element.isFB2(.image) { return [element] }
        return element.elements.flatMap { images(in: change?.applying(to: $0) ?? $0, change: change) }
    }

    static func decodeBinary(_ element: PublicationXML.Element) -> Data? {
        var data = Data()
        guard streamBinary(element, consume: { data.append($0) }) else { return nil }
        return data
    }

    /// Preserve Base64 quartets across XML character callbacks and whitespace.
    static func streamBinary(_ element: PublicationXML.Element, consume: (Data) throws -> Void) rethrows -> Bool {
        var encoded: [UInt8] = []
        let blockSize = 64 * 1024
        var padded = false
        for child in element.children {
            if case .element = child { return false }
            guard case let .text(value) = child else { continue }
            for byte in value.utf8 {
                if byte == 32 || byte == 9 || byte == 10 || byte == 13 { continue }
                if padded && byte != 61 { return false }
                if byte == 61 { padded = true }
                encoded.append(byte)
                if encoded.count == blockSize {
                    guard let block = Data(base64Encoded: Data(encoded)) else { return false }
                    try consume(block)
                    encoded.removeAll(keepingCapacity: true)
                }
            }
        }
        guard let last = Data(base64Encoded: Data(encoded)) else { return false }
        if !last.isEmpty { try consume(last) }
        return true
    }
}
