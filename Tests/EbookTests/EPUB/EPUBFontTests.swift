import EBOOKCore
import EPUB
import Foundation
import Testing
import ZIPFoundation

private let identifier = "urn:uuid:00112233-4455-6677-8899-aabbccddeeff"
private let fontPath = "OPS/Fonts/Test-é.ttf"
private let idpfAlgorithm = "http://www.idpf.org/2008/embedding"
private let adobeAlgorithm = "http://ns.adobe.com/pdf/enc#RC"
// SHA-1 of the two UTF-8 identifiers, independently calculated with Python hashlib.
private let idpfKey: [UInt8] = [
    182, 173, 70, 54, 94, 65, 11, 57, 158, 126, 35, 164, 183, 55, 149, 210, 25, 178, 48, 102,
]
private let idpfKeyWithNBSP: [UInt8] = [
    126, 170, 187, 71, 20, 126, 100, 116, 229, 73, 28, 198, 73, 145, 120, 49, 155, 4, 246, 3,
]
private let adobeKey: [UInt8] = [
    0x00, 0x11, 0x22, 0x33, 0x44, 0x55, 0x66, 0x77, 0x88, 0x99, 0xaa, 0xbb, 0xcc, 0xdd, 0xee, 0xff,
]

private let chapter = """
    <html xmlns="http://www.w3.org/1999/xhtml" xml:lang="en">
    <head><title>Chapter</title><link rel="stylesheet" type="text/css" href="font.css"/></head>
    <body><h1 id="start">A</h1><p>A</p></body>
    </html>
    """
private let navigation = """
    <html xmlns="http://www.w3.org/1999/xhtml" xmlns:epub="http://www.idpf.org/2007/ops" xml:lang="en">
    <head><title>Contents</title></head><body>
    <nav epub:type="toc"><h1>Contents</h1><ol><li><a href="chapter.xhtml#start">Chapter</a></li></ol></nav>
    </body></html>
    """
private let ncx = """
    <ncx xmlns="http://www.daisy.org/z3986/2005/ncx/" version="2005-1" xml:lang="en">
    <head><meta name="dtb:uid" content="\(identifier)"/></head>
    <docTitle><text>Font fixture</text></docTitle>
    <navMap><navPoint id="first"><navLabel><text>Chapter</text></navLabel>
    <content src="chapter.xhtml#start"/></navPoint></navMap>
    </ncx>
    """
private let css = """
    @font-face { font-family: Fixture; src: url("Fonts/Test-%C3%A9.ttf"); }
    body { font-family: Fixture, serif; }
    """

#if EPUBFontObfuscation
    @Test func readsIDPFObfuscationUsingThePackageIdentifierAndOnlyXMLWhitespaceRemoval() throws {
        let original = try fontData()
        let stored = masked(original, key: idpfKeyWithNBSP, prefix: 1040)
        let data = try makeFontFixture(
            stored: stored,
            algorithm: idpfAlgorithm,
            uid: "urn:ebook:&#xA; Font\u{00a0}Fi&#xD;&#x9;xture"
        )
        var book = try EPUB(data: data)
        #expect(try book.resourceData(id: "font") == original)
        try book.replaceTitle(with: "Edited font fixture")
        let edited = try book.data()
        let archive = try Archive(data: edited, accessMode: .read)
        #expect(try extract(fontPath, from: archive) == stored)
        #expect(try EPUB(data: edited).resourceData(id: "font") == original)
        let originalArchive = try Archive(data: data, accessMode: .read)
        #expect(
            try extract("META-INF/encryption.xml", from: archive)
                == extract("META-INF/encryption.xml", from: originalArchive)
        )
    }

    @Test func readsAdobeLegacyObfuscationUsingOnlyTheFirst1024Bytes() throws {
        let original = try fontData()
        let stored = masked(original, key: adobeKey, prefix: 1024)
        let data = try makeFontFixture(stored: stored, algorithm: adobeAlgorithm, uid: identifier)
        #expect(try EPUB(data: data).resourceData(id: "font") == original)
    }

    @Test func reportsAnObfuscatedFontWithAnIncorrectIdentifier() throws {
        let stored = masked(try fontData(), key: idpfKey, prefix: 1040)
        let data = try makeFontFixture(stored: stored, algorithm: idpfAlgorithm, uid: "urn:ebook:wrong-identifier")
        let book = try EPUB(data: data)
        #expect(throws: EPUB.Failure.invalidObfuscatedFont(fontPath)) { try book.resourceData(id: "font") }
    }

    @Test func createsIDPFObfuscatedFontWithTheRequiredOCFEntry() throws {
        let original = try fontData()
        let book = try createFontBook(font: original)
        let output = try book.data()
        let archive = try Archive(data: output, accessMode: .read)
        let stored = try extract(fontPath, from: archive)
        #expect(stored == masked(original, key: idpfKey, prefix: 1040))
        #expect(stored.prefix(1040) != original.prefix(1040))
        #expect(stored.dropFirst(1040) == original.dropFirst(1040))
        let encryption = String(decoding: try extract("META-INF/encryption.xml", from: archive), as: UTF8.self)
        #expect(encryption.contains(idpfAlgorithm))
        #expect(encryption.contains("OPS/Fonts/Test-%C3%A9.ttf"))
        #expect(!encryption.contains(identifier))
        #expect(try EPUB(data: output).resourceData(id: "font") == original)
    }
#else
    @Test func preservesObfuscatedFontsWithoutThePackageTrait() throws {
        let stored = masked(try fontData(), key: idpfKey, prefix: 1040)
        let data = try makeFontFixture(stored: stored, algorithm: idpfAlgorithm, uid: identifier)
        var book = try EPUB(data: data)
        #expect(throws: EPUB.Failure.fontObfuscationUnavailable(fontPath)) {
            try book.resourceData(id: "font")
        }
        let originalArchive = try Archive(data: data, accessMode: .read)
        try book.replaceTitle(with: "Edited font fixture")
        let edited = try Archive(data: book.data(), accessMode: .read)
        #expect(try extract(fontPath, from: edited) == stored)
        #expect(
            try extract("META-INF/encryption.xml", from: edited)
                == extract("META-INF/encryption.xml", from: originalArchive)
        )
        #expect(throws: EPUB.CreationError.fontObfuscationUnavailable("font")) {
            try createFontBook(font: fontData())
        }
    }
#endif

@Test func refusesToObfuscateNonFontAssets() {
    #expect(throws: EPUB.CreationError.invalidResource(id: "font", field: "obfuscateFont")) {
        try createFontBook(font: Data("not a font".utf8))
    }
}

#if EPUBFontObfuscation && (os(macOS) || os(Linux))
    @Test(
        .enabled(if: ProcessInfo.processInfo.environment["SWIFT_EBOOK_EPUBCHECK"] != nil),
        arguments: [EPUB.Version.epub2, .epub3]
    )
    func generatedEPUBWithObfuscatedFontPassesEPUBCheck(version: EPUB.Version) throws {
        let validatorPath = try #require(ProcessInfo.processInfo.environment["SWIFT_EBOOK_EPUBCHECK"])
        let folder = try epubTestDirectory()
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("font.epub")
        try createFontBook(font: fontData(), version: version).write(to: file)
        let validator = Process()
        validator.executableURL = URL(fileURLWithPath: validatorPath)
        validator.arguments = [file.path]
        try validator.run()
        validator.waitUntilExit()
        #expect(validator.terminationStatus == 0)
    }
#endif

private func createFontBook(font: Data, version: EPUB.Version = .epub3) throws -> EPUB {
    let toc: EPUB.Asset =
        switch version {
        case .epub2:
            .init(id: "nav", mediaType: .ncx, source: .file(path: "OPS/toc.ncx", data: Data(ncx.utf8)))
        case .epub3:
            .init(
                id: "nav",
                mediaType: .xhtml,
                source: .file(path: "OPS/nav.xhtml", data: Data(navigation.utf8))
            )
        }
    let fontType = version == .epub2 ? MediaType.legacyOpenType : MediaType.trueType
    return try EPUB(
        version: version,
        title: "Font fixture",
        language: "en",
        identifier: identifier,
        assets: [
            .init(
                id: "chapter",
                mediaType: .xhtml,
                source: .file(path: "OPS/chapter.xhtml", data: Data(chapter.utf8))
            ),
            toc,
            .init(id: "css", mediaType: .css, source: .file(path: "OPS/font.css", data: Data(css.utf8))),
            .init(id: "font", mediaType: .init(rawValue: fontType), source: .file(path: fontPath, data: font), obfuscateFont: true),
        ],
        readingOrder: [.init(resourceID: "chapter")],
        navigationID: "nav"
    )
}

private func masked(_ data: Data, key: [UInt8], prefix: Int) -> Data {
    let mask = Array(repeating: key, count: prefix / key.count).flatMap { $0 }
    return Data(zip(data, mask).map { $0 ^ $1 }) + data.dropFirst(prefix)
}

private func makeFontFixture(stored: Data, algorithm: String, uid: String) throws -> Data {
    let container = """
        <container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container">
        <rootfiles><rootfile full-path="OPS/book.opf" media-type="application/oebps-package+xml"/></rootfiles>
        </container>
        """
    let package = """
        <package xmlns="http://www.idpf.org/2007/opf" version="3.0" unique-identifier="pub">
        <metadata xmlns:dc="http://purl.org/dc/elements/1.1/">
        <dc:identifier id="pub">\(uid)</dc:identifier><dc:title>Font fixture</dc:title><dc:language>en</dc:language>
        <meta property="dcterms:modified">2026-01-01T00:00:00Z</meta></metadata>
        <manifest>
        <item id="font" href="Fonts/Test-%C3%A9.ttf" media-type="font/ttf"/>
        <item id="css" href="font.css" media-type="text/css"/>
        <item id="chapter" href="chapter.xhtml" media-type="application/xhtml+xml"/>
        <item id="nav" href="nav.xhtml" media-type="application/xhtml+xml" properties="nav"/>
        </manifest><spine><itemref idref="chapter"/></spine>
        </package>
        """
    let protection = """
        <encryption xmlns="urn:oasis:names:tc:opendocument:xmlns:container" xmlns:e="http://www.w3.org/2001/04/xmlenc#">
        <e:EncryptedData><e:EncryptionMethod Algorithm="\(algorithm)"/>
        <e:CipherData><e:CipherReference URI="OPS/Fonts/Test-%C3%A9.ttf"/></e:CipherData></e:EncryptedData>
        </encryption>
        """
    let entries = [
        ("mimetype", "application/epub+zip"), ("META-INF/container.xml", container),
        ("META-INF/encryption.xml", protection), ("OPS/book.opf", package),
        ("OPS/chapter.xhtml", chapter), ("OPS/nav.xhtml", navigation), ("OPS/font.css", css),
    ].map { ($0.0, Data($0.1.utf8)) }
    return try makeEPUBArchive(entries + [(fontPath, stored)])
}

// A synthetic three-glyph TrueType fixture generated for these tests.
private func fontData() throws -> Data {
    let base64 = """
        AAEAAAAKAIAAAwAgT1MvMkUAQ8oAAAEoAAAAYGNtYXAAdABcAAABlAAAADxnbHlmKuPYSAAAAdgAAAAkaGVhZBW9ZpIAAACs
        AAAANmhoZWEFZgGyAAAA5AAAACRobXR4BcgAHgAAAYgAAAAMbG9jYQAAABIAAAHQAAAACG1heHAABQAIAAABCAAAACBuYW1l
        50f4MQAAAfwAAARZcG9zdAAIACQAAAZYAAAAKAABAAAAAQAAtGeaBl8PPPUAAwPoAAAAANoxkYAAAAAA2jGRgAAeAAACJgKy
        AAAAAwACAAAAAAAAAAEAAAMg/zgAAAJYAB4AHgImAAEAAAAAAAAAAAAAAAAAAAADAAEAAAADAAYAAQAAAAAAAgAAAAAAAAAA
        AAAAAAAAAAAAAwHtAZAABQAEAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAABAAAAAAAAAAAAAAAAPz8/PwAA
        ACAAQQMg/zgAAAMgAMgAAAAAAAAAAAAAAAAAAAAgAAACWAAAASwAAAJEAB4AAAACAAAAAwAAABQAAwABAAAAFAAEACgAAAAG
        AAQAAQACACAAQf//AAAAIABB////4f/BAAEAAAAAAAAAAAAAAAAAEgABAB4AAAImArIABQAAMwEBIwMDHgEEAQRkoKACsv1O
        AfT+DAAAAA4ArgABAAAAAAAAADUAAAABAAAAAAABABMANQABAAAAAAACAAcASAABAAAAAAADABIATwABAAAAAAAEABsAYQAB
        AAAAAAAGABkAfAABAAAAAAAKAKQAlQADAAEECQAAAGoBOQADAAEECQABACYBowADAAEECQACAA4ByQADAAEECQADACQB1wAD
        AAEECQAEADYB+wADAAEECQAGADICMQADAAEECQAKAUgCY1B1YmxpYyBkb21haW4gdGVzdCBzcGVjaW1lbiBnZW5lcmF0ZWQg
        Zm9yIHN3aWZ0LWVib29rU3dpZnQgRWJvb2sgRml4dHVyZVJlZ3VsYXJTd2lmdCBFYm9vayBGb250IDFTd2lmdCBFYm9vayBG
        aXh0dXJlIFJlZ3VsYXJTd2lmdEVib29rRml4dHVyZS1SZWd1bGFyU3ludGhldGljIHRlc3QgZm9udC4gT25seSB0aGUgbGV0
        dGVyIEEgaGFzIGFuIG91dGxpbmUuIFRoaXMgZGVzY3JpcHRpb24gcGFkcyB0aGUgZm9udCBzbyB0aGUgb2JmdXNjYXRpb24g
        dGVzdHMgY292ZXIgYnl0ZXMgYmVmb3JlIGFuZCBhZnRlciB0aGUgZml4ZWQgcHJlZml4IGxlbmd0aC4AUAB1AGIAbABpAGMA
        IABkAG8AbQBhAGkAbgAgAHQAZQBzAHQAIABzAHAAZQBjAGkAbQBlAG4AIABnAGUAbgBlAHIAYQB0AGUAZAAgAGYAbwByACAA
        cwB3AGkAZgB0AC0AZQBiAG8AbwBrAFMAdwBpAGYAdAAgAEUAYgBvAG8AawAgAEYAaQB4AHQAdQByAGUAUgBlAGcAdQBsAGEA
        cgBTAHcAaQBmAHQAIABFAGIAbwBvAGsAIABGAG8AbgB0ACAAMQBTAHcAaQBmAHQAIABFAGIAbwBvAGsAIABGAGkAeAB0AHUA
        cgBlACAAUgBlAGcAdQBsAGEAcgBTAHcAaQBmAHQARQBiAG8AbwBrAEYAaQB4AHQAdQByAGUALQBSAGUAZwB1AGwAYQByAFMA
        eQBuAHQAaABlAHQAaQBjACAAdABlAHMAdAAgAGYAbwBuAHQALgAgAE8AbgBsAHkAIAB0AGgAZQAgAGwAZQB0AHQAZQByACAA
        QQAgAGgAYQBzACAAYQBuACAAbwB1AHQAbABpAG4AZQAuACAAVABoAGkAcwAgAGQAZQBzAGMAcgBpAHAAdABpAG8AbgAgAHAA
        YQBkAHMAIAB0AGgAZQAgAGYAbwBuAHQAIABzAG8AIAB0AGgAZQAgAG8AYgBmAHUAcwBjAGEAdABpAG8AbgAgAHQAZQBzAHQA
        cwAgAGMAbwB2AGUAcgAgAGIAeQB0AGUAcwAgAGIAZQBmAG8AcgBlACAAYQBuAGQAIABhAGYAdABlAHIAIAB0AGgAZQAgAGYA
        aQB4AGUAZAAgAHAAcgBlAGYAaQB4ACAAbABlAG4AZwB0AGgALgAAAAACAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
        AAMAAAADACQ=
        """
    return try #require(Data(base64Encoded: base64, options: .ignoreUnknownCharacters))
}
