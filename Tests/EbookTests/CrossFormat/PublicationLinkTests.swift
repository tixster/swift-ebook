import EBOOKCore
import EPUB
import FB2
import Foundation
import Testing

@Test(arguments: [EPUB.Version.epub2, .epub3])
func diagnosesBrokenEPUBNavigationAndFootnoteLinks(version: EPUB.Version) throws {
    let data = try linkEPUB(version: version, navigationAnchor: "missing-start", noteAnchor: "different-id")
    let book = try EPUB(data: data)
    let nav = try #require(book.navigationDocument)
    let issues = book.linkDiagnostics()
    let navPath = version == .epub2 ? "OPS/navigation/toc.ncx" : "OPS/navigation/toc.xhtml"

    #expect(nav.location == .archive(path: navPath))
    #expect(issues.map(\.code) == [.missingAnchor, .missingAnchor])
    let navigationIssue = try #require(issues.first { $0.source == navPath })
    #expect(navigationIssue.href == "../text/caf%C3%A9.xhtml#missing-start")
    #expect(navigationIssue.target == "OPS/text/café.xhtml#missing-start")
    let footnoteIssue = try #require(issues.first { $0.source == "OPS/text/café.xhtml" })
    #expect(footnoteIssue.href == "../notes.xhtml#note%2D1")
    #expect(footnoteIssue.target == "OPS/notes.xhtml#note-1")
    #expect(try book.tableOfContents().first?.href == "../text/caf%C3%A9.xhtml#missing-start")

    #expect(throws: EPUB.Failure.invalidLinks(issues)) {
        try EPUB(data: data, linkValidation: .onOpen)
    }
    let recovered = try EPUB(data: data, mode: .recovery, linkValidation: .onOpen)
    #expect(recovered.linkDiagnostics() == issues)
    #expect(throws: EPUB.Failure.invalidLinks(issues)) { try recovered.data() }
    #expect(throws: NoteResolutionError.self) {
        try recovered.resolveNote(.init(.link, attributes: ["href": "../notes.xhtml#note%2D1"]), from: "chapter")
    }
}

@Test func resolvesAnUnmarkedXHTMLNoteThroughTheDocumentsBaseURL() throws {
    let data = try linkEPUB(version: .epub3, navigationAnchor: "start", noteAnchor: "note-1", useBase: true)
    let book = try EPUB(data: data)
    let resolved = try book.resolveNote(.init(.link, attributes: ["href": "notes.xhtml#note%2D1"]), from: "chapter")
    #expect(resolved.location.documentPath == "OPS/notes.xhtml")
    #expect(resolved.location.anchor == "note-1")
    #expect(resolved.note.blocks.first?.plainText == "Footnote.")
    #expect(resolved.backlinks.isEmpty)
}

@Test(arguments: [EPUB.Version.epub2, .epub3])
func reportsDuplicateEPUBIDsOncePerDocumentEvenWithoutIncomingLinks(version: EPUB.Version) throws {
    let data = try linkEPUB(
        version: version,
        navigationAnchor: "start",
        noteAnchor: "note-1",
        extraChapterMarkup: """
            <p id="repeated">First</p><p id="repeated">Second</p><p id="repeated">Third</p>
            <p id="same" xml:id="same">One element with two attributes</p>
            <p id="note-1">The same ID in a different document is fine.</p>
            """
    )
    let book = try EPUB(data: data)
    let issues = book.linkDiagnostics()
    #expect(issues.map(\.code) == [.duplicateAnchor])
    #expect(issues.first?.source == "OPS/text/café.xhtml")
    #expect(issues.first?.target == "OPS/text/café.xhtml#repeated")
    #expect(throws: EPUB.Failure.invalidLinks(issues)) {
        try EPUB(data: data, linkValidation: .onOpen)
    }
    let recovered = try EPUB(data: data, mode: .recovery, linkValidation: .onOpen)
    #expect(recovered.linkDiagnostics() == issues)
    #expect(throws: EPUB.Failure.invalidLinks(issues)) { try recovered.data() }
}

@Test func checksEPUBBaseURLsAndKeepsMissingFilesSeparateFromInvalidRelativePaths() throws {
    let data = try linkEPUB(
        version: .epub3,
        navigationAnchor: "start",
        noteAnchor: "note-1",
        useBase: true,
        additionalLinks: ["missing.xhtml#id", "../../outside.xhtml", "https://example.org/absent#external"]
    )
    let book = try EPUB(data: data)
    let issues = book.linkDiagnostics()
    #expect(issues.map(\.code) == [.missingDocument, .invalidReference])
    #expect(issues.map(\.href) == ["missing.xhtml#id", "../../outside.xhtml"])
    #expect(issues.map(\.target) == ["OPS/missing.xhtml#id", nil])
    #expect(issues.allSatisfy { $0.source == "OPS/text/café.xhtml" })

    let folder = try epubTestDirectory()
    defer { try? FileManager.default.removeItem(at: folder) }
    let destination = folder.appendingPathComponent("existing.epub")
    let original = Data("existing destination".utf8)
    try original.write(to: destination)
    #expect(throws: EPUB.Failure.invalidLinks(issues)) { try book.write(to: destination) }
    #expect(try Data(contentsOf: destination) == original)
}

@Test func buildsFB2FromChaptersAndDiagnosesBrokenFootnotes() throws {
    let book = try chapterFB2()
    let reopened = try FB2(data: book.data(container: .zip))
    #expect(reopened.linkDiagnostics.isEmpty)
    #expect(reopened.textSection(id: "chapter")?.title.first?.plainText == "Chapter")
    #expect(reopened.textSection(id: "chapter")?.paragraphs.first?.plainText == "Before bold note [1].")
    #expect(reopened.textBodies.last?.name == "notes")
    #expect(reopened.textSection(id: "сноска")?.paragraphs.first?.plainText == "The footnote.")
    let text = String(decoding: try book.data(), as: UTF8.self)
    let broken = Data(text.replacingOccurrences(of: "id=\"сноска\"", with: "id=\"removed\"").utf8)
    let recovery = try FB2(data: broken, mode: .recovery)
    let issues = recovery.linkDiagnostics
    #expect(issues.count == 1)
    #expect(issues.first?.code == .missingAnchor)
    #expect(issues.first?.source == "/FictionBook/body[1]/section[1]/p[1]/a[1]")
    #expect(issues.first?.href == "#%D1%81%D0%BD%D0%BE%D1%81%D0%BA%D0%B0")
    #expect(issues.first?.target == "#сноска")
    #expect(throws: FB2.Failure.invalidLinks(issues)) { try FB2(data: broken) }
    #expect(throws: FB2.Failure.invalidLinks(issues)) { try recovery.data() }
}

#if os(macOS) || os(Linux)
    @Test(
        .enabled(if: ProcessInfo.processInfo.environment["SWIFT_EBOOK_EPUBCHECK"] != nil),
        arguments: [EPUB.Version.epub2, .epub3]
    )
    func repairedEPUBLinksPassEPUBCheck(version: EPUB.Version) throws {
        let validatorPath = try #require(ProcessInfo.processInfo.environment["SWIFT_EBOOK_EPUBCHECK"])
        let input = try linkEPUB(version: version, navigationAnchor: "start", noteAnchor: "note-1")
        let book = try EPUB(data: input, linkValidation: .onOpen)
        #expect(book.linkDiagnostics().isEmpty)

        let folder = try epubTestDirectory()
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("repaired.epub")
        try book.write(to: file)
        try runLinkValidator(path: validatorPath, arguments: [file.path])
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["SWIFT_EBOOK_FB2_SCHEMA"] != nil))
    func fb2WithChaptersAndFootnotesPassesXSDValidation() throws {
        let schema = try #require(ProcessInfo.processInfo.environment["SWIFT_EBOOK_FB2_SCHEMA"])
        let folder = try epubTestDirectory()
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("chapters.fb2")
        try chapterFB2().write(to: file)
        try runLinkValidator(
            path: "/usr/bin/env",
            arguments: ["xmllint", "--nonet", "--noout", "--schema", schema, file.path]
        )
    }

    private func runLinkValidator(path: String, arguments: [String]) throws {
        let validator = Process()
        validator.executableURL = URL(fileURLWithPath: path)
        validator.arguments = arguments
        try validator.run()
        validator.waitUntilExit()
        #expect(validator.terminationStatus == 0)
    }
#endif

private func chapterFB2() throws -> FB2 {
    let note = FB2.Section(id: "сноска", title: "Note", blocks: [.paragraph("The footnote.")])
    let href = try #require(note.href)
    let link = RichText.element(
        .init(.link, children: [.text("[1]")], attributes: ["href": href, "type": "note"])
    )
    let paragraph: [RichText] = [.text("Before "), .bold([.text("bold")]), .text(" note "), link, .text(".")]
    return try FB2(
        title: "FB2 with footnotes",
        language: "en",
        authors: [.init(nickname: "Author")],
        sections: [.init(id: "chapter", title: "Chapter", blocks: [.richParagraph(paragraph)])],
        notes: [note]
    )
}

private func linkEPUB(
    version: EPUB.Version,
    navigationAnchor: String,
    noteAnchor: String,
    useBase: Bool = false,
    additionalLinks: [String] = [],
    extraChapterMarkup: String = ""
) throws -> Data {
    let identifier = "urn:uuid:2e9e9c49-547d-48b4-9493-8b0618b89712"
    let container = """
        <container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container">
        <rootfiles><rootfile full-path="OPS/book.opf" media-type="application/oebps-package+xml"/></rootfiles>
        </container>
        """
    let navName = version == .epub2 ? "toc.ncx" : "toc.xhtml"
    let navType = version == .epub2 ? MediaType.ncx : MediaType.xhtml
    let navProperties = version == .epub3 ? #" properties="nav""# : ""
    let tocAttribute = version == .epub2 ? #" toc="toc""# : ""
    let modified = version == .epub3 ? #"<meta property="dcterms:modified">2026-01-01T00:00:00Z</meta>"# : ""
    let package = """
        <package xmlns="http://www.idpf.org/2007/opf" version="\(version.rawValue)" unique-identifier="uid">
        <metadata xmlns:dc="http://purl.org/dc/elements/1.1/">
        <dc:identifier id="uid">\(identifier)</dc:identifier><dc:title>Links</dc:title><dc:language>en</dc:language>
        \(modified)
        </metadata><manifest>
        <item id="chapter" href="text/caf%C3%A9.xhtml" media-type="application/xhtml+xml"/>
        <item id="notes" href="notes.xhtml" media-type="application/xhtml+xml"/>
        <item id="toc" href="navigation/\(navName)" media-type="\(navType)"\(navProperties)/>
        </manifest><spine\(tocAttribute)><itemref idref="chapter"/><itemref idref="notes" linear="no"/></spine>
        </package>
        """
    let navHref = "../text/caf%C3%A9.xhtml#\(navigationAnchor)"
    let nav: String
    switch version {
    case .epub2:
        nav = """
            <ncx xmlns="http://www.daisy.org/z3986/2005/ncx/" version="2005-1" xml:lang="en">
            <head><meta name="dtb:uid" content="\(identifier)"/></head><docTitle><text>Links</text></docTitle>
            <navMap><navPoint id="item"><navLabel><text>Chapter</text></navLabel>
            <content src="\(navHref)"/></navPoint></navMap></ncx>
            """
    case .epub3:
        nav = """
            <html xmlns="http://www.w3.org/1999/xhtml" xmlns:epub="http://www.idpf.org/2007/ops" xml:lang="en">
            <head><title>Contents</title></head><body>
            <nav epub:type="toc"><ol><li><a href="\(navHref)">Chapter</a></li></ol></nav>
            </body></html>
            """
    }
    let base = useBase ? #"<base href="../"/>"# : ""
    let noteHref = (useBase ? "" : "../") + "notes.xhtml#note%2D1"
    let extra = additionalLinks.map { "<a href=\"\($0)\">link</a>" }.joined()
    let chapter = """
        <html xmlns="http://www.w3.org/1999/xhtml" xml:lang="en">
        <head><title>Chapter</title>\(base)</head><body><h1 id="start">Chapter</h1>
        <p><a href="\(noteHref)">[1]</a>\(extra)</p>\(extraChapterMarkup)</body></html>
        """
    let notes = """
        <html xmlns="http://www.w3.org/1999/xhtml" xml:lang="en">
        <head><title>Notes</title></head><body><p id="\(noteAnchor)">Footnote.</p></body></html>
        """
    return try makeEPUBArchive([
        ("mimetype", Data("application/epub+zip".utf8)), ("META-INF/container.xml", Data(container.utf8)),
        ("OPS/book.opf", Data(package.utf8)), ("OPS/navigation/\(navName)", Data(nav.utf8)),
        ("OPS/text/café.xhtml", Data(chapter.utf8)), ("OPS/notes.xhtml", Data(notes.utf8)),
    ])
}
