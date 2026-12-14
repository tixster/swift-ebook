import EBOOKCore

#if EPUBFontObfuscation
    import Crypto
#endif

#if canImport(FoundationEssentials)
    import FoundationEssentials
#else
    import Foundation
#endif

enum EPUBFontObfuscation: String {
    case idpf = "http://www.idpf.org/2008/embedding"
    case adobe = "http://ns.adobe.com/pdf/enc#RC"

    #if EPUBFontObfuscation
        static let isEnabled = true
    #else
        static let isEnabled = false
    #endif

    static func supports(mediaType: String) -> Bool {
        MediaType.fonts.contains(mediaType.lowercased())
    }

    static func hasFontHeader(_ data: Data) -> Bool {
        switch String(decoding: data.prefix(4), as: UTF8.self) {
        case "\u{0}\u{1}\u{0}\u{0}", "OTTO", "ttcf", "wOFF", "wOF2", "true", "typ1":
            true
        default:
            false
        }
    }

    /// Both algorithms use the same transform for masking and restoring bytes.
    func transform(_ input: Data, identifier: String?) -> Data? {
        #if EPUBFontObfuscation
            guard let identifier else { return nil }
            let normalized = identifier.utf8.filter { byte in
                byte != 0x20 && byte != 0x09 && byte != 0x0D && byte != 0x0A
            }
            guard !normalized.isEmpty else { return nil }

            let key: [UInt8]
            let prefixLength: Int
            switch self {
            case .idpf:
                key = Array(Insecure.SHA1.hash(data: Data(normalized)))
                prefixLength = 1040
            case .adobe:
                let identifier = String(decoding: normalized, as: UTF8.self)
                let uuidString =
                    identifier.lowercased().hasPrefix("urn:uuid:")
                    ? String(identifier.dropFirst(9)) : identifier
                guard let uuid = UUID(uuidString: uuidString) else { return nil }
                let bytes = uuid.uuid
                key = [
                    bytes.0, bytes.1, bytes.2, bytes.3, bytes.4, bytes.5, bytes.6, bytes.7,
                    bytes.8, bytes.9, bytes.10, bytes.11, bytes.12, bytes.13, bytes.14, bytes.15,
                ]
                prefixLength = 1024
            }

            var result = input
            do {
                var bytes = result.mutableSpan
                for index in 0..<min(prefixLength, bytes.count) {
                    bytes[index] ^= key[index % key.count]
                }
            }
            return result
        #else
            return nil
        #endif
    }

    static func idpfEncryptionDocument(paths: [String]) throws -> Data {
        let entries = paths.map { path in
            """
            <enc:EncryptedData>
              <enc:EncryptionMethod Algorithm="\(Self.idpf.rawValue)"/>
              <enc:CipherData><enc:CipherReference URI="\(PublicationXML.escape(path, attribute: true))"/></enc:CipherData>
            </enc:EncryptedData>
            """
        }.joined(separator: "\n")
        let document = """
            <?xml version="1.0" encoding="UTF-8"?>
            <encryption xmlns="\(XMLNamespace.ocf)" xmlns:enc="\(XMLNamespace.encryption)">
            \(entries)
            </encryption>
            """
        return try PublicationXML.encode(document)
    }
}
