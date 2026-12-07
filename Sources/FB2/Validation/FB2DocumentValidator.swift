import EBOOKCore
import Foundation

enum FB2DocumentValidator {
    static func indexBinaries(
        in root: PublicationXML.Element,
        validating: Bool = true
    ) -> (binaries: [[UInt8]: PublicationXML.Element], diagnostics: [FB2.Diagnostic]) {
        var binaries: [[UInt8]: PublicationXML.Element] = [:]
        var diagnostics: [FB2.Diagnostic] = []
        for (index, binary) in root.all("binary").enumerated() {
            let path = "/FictionBook/binary[\(index + 1)]"
            let id = binary.attributes["id"]
            if let id, !id.isEmpty, binaries[Array(id.utf8)] == nil {
                binaries[Array(id.utf8)] = binary
            }
            if validating,
                id?.isEmpty != false || binary.attributes["content-type"] == nil || decodeBinary(binary) == nil
            {
                diagnostics.append(FB2.Diagnostic(code: .invalidBinary, path: path, reference: id))
            }
        }
        return (binaries, diagnostics)
    }

    static func validate(_ root: PublicationXML.Element, binaryIDs: Set<[UInt8]>) -> [FB2.Diagnostic] {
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
        for (index, image) in images(in: root).enumerated() {
            let path = "(/FictionBook//image)[\(index + 1)]"
            guard let link = image.link else { continue }
            if link.hasPrefix("#") {
                let fragment = String(link.dropFirst())
                if !binaryIDs.contains(Array((fragment.removingPercentEncoding ?? fragment).utf8)) {
                    diagnostics.append(FB2.Diagnostic(code: .unresolvedImage, path: path, reference: link))
                }
            }
        }
        return diagnostics + FB2BlockValidation.diagnostics(in: root)
    }

    static func images(in element: PublicationXML.Element) -> [PublicationXML.Element] {
        if element.isFB2("image") { return [element] }
        return element.elements.flatMap { images(in: $0) }
    }

    static func decodeBinary(_ element: PublicationXML.Element) -> Data? {
        guard element.elements.isEmpty else { return nil }
        let bytes = element.text.utf8.filter { byte in
            byte != 0x20 && byte != 0x9 && byte != 0xA && byte != 0xD
        }
        return Data(base64Encoded: Data(bytes))
    }
}
