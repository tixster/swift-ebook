import EBOOK
import EBOOKCore
import EPUB
import Foundation
import Testing
import ZIPFoundation

private let container = """
    <?xml version="1.0" encoding="UTF-8"?>
    <container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container">
      <rootfiles>
        <rootfile full-path="OPS/book.opf" media-type="application/oebps-package+xml"/>
      </rootfiles>
    </container>
    """

private let package = """
    <?xml version="1.0" encoding="UTF-8"?>
    <package xmlns="http://www.idpf.org/2007/opf" version="3.0" unique-identifier="book-id">
      <metadata xmlns:dc="http://purl.org/dc/elements/1.1/">
        <dc:identifier id="book-id">urn:uuid:daa7abcd-a147-4be1-9fd0-e57098cbf325</dc:identifier>
        <dc:title id="main-title" xml:lang="ru">Старое название</dc:title>
        <dc:title xml:lang="en">An English title</dc:title>
        <dc:creator id="author">Анна Иванова</dc:creator>
        <dc:language>ru</dc:language>
        <meta property="file-as" refines="#author">Иванова, Анна</meta>
        <meta property="dcterms:modified">2026-01-01T00:00:00Z</meta>
      </metadata>
      <manifest>
        <item id="nav" href="nav.xhtml" media-type="application/xhtml+xml" properties="nav"/>
        <item id="ch1" href="text/chapter.xhtml" media-type="application/xhtml+xml"/>
        <item id="cover" href="../art/caf%C3%A9.svg" media-type="image/svg+xml" properties="cover-image"/>
        <item id="css" href="styles/main.css" media-type="text/css"/>
      </manifest>
      <spine><itemref idref="ch1"/><itemref idref="nav" linear="no"/></spine>
    </package>
    """

private let navigation = """
    <?xml version="1.0" encoding="UTF-8"?>
    <html xmlns="http://www.w3.org/1999/xhtml" xmlns:epub="http://www.idpf.org/2007/ops" xml:lang="ru">
      <head><title>Оглавление</title></head>
      <body><nav epub:type="toc" id="toc"><h1>Оглавление</h1><ol>
        <li><span>Раздел</span><ol>
          <li><a href="text/chapter.xhtml#start">Первая <em>глава</em></a></li>
        </ol></li>
      </ol></nav></body>
    </html>
    """

private let chapter = """
    <?xml version="1.0" encoding="UTF-8"?>
    <html xmlns="http://www.w3.org/1999/xhtml" xml:lang="ru">
      <head><title>Первая глава</title><link rel="stylesheet" href="../styles/main.css"/></head>
      <body><h1 id="start">Первая глава</h1><p>До <em>важного</em> после.</p>
        <img src="../../art/caf%C3%A9.svg" alt="Обложка"/>
        <p><a href="../nav.xhtml#toc">Оглавление</a></p>
      </body>
    </html>
    """

private let cover = """
    <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 100 100">
      <title>Обложка</title><rect width="100" height="100" fill="teal"/>
    </svg>
    """

@Test func editsTheMainTitleAndPreservesEPUBResourcesAndMetadata() throws {
    let source = try makeEPUB()
    var book = try EPUB(data: source)
    #expect(book.version == .epub3)
    #expect(book.packagePath == "OPS/book.opf")
    #expect(book.title == "Старое название")
    #expect(book.metadata.authors == ["Анна Иванова"])
    #expect(book.metadata.languages == ["ru"])
    #expect(book.identifier == "urn:uuid:daa7abcd-a147-4be1-9fd0-e57098cbf325")
    #expect(book.readingOrder.map(\.resourceID) == ["ch1", "nav"])
    #expect(book.readingOrder.map(\.isLinear) == [true, false])
    #expect(book.coverImage?.location == .archive(path: "art/café.svg"))
    #expect(try book.resourceData(id: "cover") == Data(cover.utf8))
    #expect(try book.resourceData(id: #require(book.navigationDocument?.id)) == Data(navigation.utf8))

    let toc = try book.tableOfContents()
    #expect(toc.first?.title == "Раздел")
    #expect(toc.first?.href == nil)
    #expect(toc.first?.children.first?.title == "Первая глава")
    #expect(toc.first?.children.first?.href == "text/chapter.xhtml#start")

    try book.replaceTitle(with: "Новое <название> & текст", modifiedAt: Date(timeIntervalSince1970: 1_788_000_000))
    let output = try book.data()
    let reopened = try EPUB(data: output)
    #expect(reopened.titles == ["Новое <название> & текст", "An English title"])
    #expect(reopened.readingOrder == book.readingOrder)
    #expect(reopened.resources == book.resources)

    let before = try Archive(data: source, accessMode: .read)
    let after = try Archive(data: output, accessMode: .read)
    for entry in before where entry.path != "OPS/book.opf" {
        #expect(try extract(entry.path, from: after) == extract(entry.path, from: before))
    }
    let opf = String(decoding: try extract("OPS/book.opf", from: after), as: UTF8.self)
    #expect(opf.contains(#"<dc:title id="main-title" xml:lang="ru">"#))
    #expect(opf.contains(##"<meta property="file-as" refines="#author">Иванова, Анна</meta>"##))
    #expect(opf.contains("2026-08-29T10:40:00Z"))
    #expect(Array(output.prefix(4)) == [0x50, 0x4b, 0x03, 0x04])
    #expect(Array(output[8..<10]) == [0, 0])
    #expect(Array(output[28..<30]) == [0, 0])
    #expect(String(decoding: output[30..<38], as: UTF8.self) == "mimetype")
}

@Test func opensFromURLAndAtomicallyReplacesTheSameFile() throws {
    let folder = try epubTestDirectory()
    defer { try? FileManager.default.removeItem(at: folder) }
    let url = folder.appendingPathComponent("book.epub")
    try makeEPUB().write(to: url)

    var book = try EPUB(contentsOf: url)
    try book.replaceTitle(with: "Новое название")
    try book.write(to: url)
    let reopened = try EPUB(contentsOf: url)
    #expect(reopened.title == "Новое название")
    #expect(try reopened.resourceData(id: "ch1") == Data(chapter.utf8))
}

@Test func recoversTheEPUB3TOCFromSpineNCXWhenTheXHTMLListIsWrapped() throws {
    let wrappedNavigation =
        navigation.replacingOccurrences(of: "</h1><ol>", with: "</h1><section><ol>")
        .replacingOccurrences(of: "</ol></nav>", with: "</ol></section></nav>")
    let ncx = """
        <ncx xmlns="http://www.daisy.org/z3986/2005/ncx/" version="2005-1" xml:lang="ru">
          <head>
            <meta name="dtb:uid" content="urn:uuid:daa7abcd-a147-4be1-9fd0-e57098cbf325"/>
            <meta name="dtb:depth" content="1"/><meta name="dtb:totalPageCount" content="0"/>
            <meta name="dtb:maxPageNumber" content="0"/>
          </head>
          <docTitle><text>Оглавление</text></docTitle>
          <navMap><navPoint id="first" playOrder="1"><navLabel><text>Из NCX</text></navLabel>
            <content src="../../text/chapter.xhtml#start"/>
          </navPoint></navMap>
        </ncx>
        """
    let ncxPath = "OPS/legacy/navigation/contents.ncx"
    let opf = package.replacingOccurrences(
        of: "</manifest>",
        with: """
            <item id="ncx" href="legacy/navigation/contents.ncx" media-type="application/x-dtbncx+xml"/>
            </manifest>
            """
    )
    let opfWithSpineTOC = opf.replacingOccurrences(of: "<spine>", with: #"<spine toc="ncx">"#)
    let data = try makeEPUB(opf: opfWithSpineTOC, navigationXHTML: wrappedNavigation, extras: [(ncxPath, ncx)])

    let strict = try EPUB(data: data)
    #expect(throws: EPUB.Failure.invalidNavigationDocument) { try strict.tableOfContents() }
    let recovery = try EPUB(data: data, mode: .recovery)
    let contents = try recovery.tableOfContentsWithDiagnostics()
    #expect(recovery.navigationDocument?.id == "nav")
    #expect(contents.source.id == "ncx")
    #expect(contents.diagnostics.map(\.code) == [.navigationFallbackToNCX])
    #expect(contents.diagnostics.map(\.context) == [ncxPath])
    #expect(try recovery.tableOfContents() == contents.items)
    let first = try #require(contents.items.first)
    #expect(first.title == "Из NCX")
    #expect(first.href == "../../text/chapter.xhtml#start")
    #expect(first.target?.resource?.id == "ch1")
    #expect(first.target?.fragment == "start")
    #expect(try EBOOK(epub: recovery).navigation.first?.target == "OPS/text/chapter.xhtml#start")

    let validData = try makeEPUB(opf: opfWithSpineTOC, extras: [(ncxPath, ncx)])
    let valid = try EPUB(data: validData, mode: .recovery).tableOfContentsWithDiagnostics()
    #expect(valid.source.id == "nav")
    #expect(valid.diagnostics.isEmpty)
    let unreferencedData = try makeEPUB(opf: opf, navigationXHTML: wrappedNavigation, extras: [(ncxPath, ncx)])
    let unreferenced = try EPUB(data: unreferencedData, mode: .recovery)
    #expect(throws: EPUB.Failure.invalidNavigationDocument) { try unreferenced.tableOfContents() }
}

@Test func resolvesRelativeTOCTargetsAndKeepsDistinctFragmentsForTheSameResource() throws {
    let nav = """
        <html xmlns="http://www.w3.org/1999/xhtml" xmlns:epub="http://www.idpf.org/2007/ops">
          <head><title>Contents</title><base href="toc/"/></head>
          <body><nav epub:type="toc" id="toc"><ol>
            <li><a href="../text/chapter.xhtml#start">Chapter</a></li>
            <li><a href="../text/./chapter.xhtml#%65nd">End</a></li>
            <li><a href="../text/chapter.xhtml">Whole chapter</a></li>
            <li><a href="https://example.com/">External</a></li>
          </ol></nav></body>
        </html>
        """
    let chapterXHTML = chapter.replacingOccurrences(of: "<p>До ", with: #"<p id="end">До "#)
    let book = try EPUB(data: makeEPUB(navigationXHTML: nav, chapterXHTML: chapterXHTML))
    let items = try book.tableOfContents()
    #expect(
        items.map(\.href) == [
            "../text/chapter.xhtml#start",
            "../text/./chapter.xhtml#%65nd",
            "../text/chapter.xhtml",
            "https://example.com/",
        ]
    )
    let chapterPath = "OPS/text/chapter.xhtml"
    #expect(items.map { $0.target?.path } == [chapterPath, chapterPath, chapterPath, nil])
    #expect(items.map { $0.target?.resource?.id } == ["ch1", "ch1", "ch1", nil])
    #expect(items.map { $0.target?.fragment } == ["start", "end", nil, nil])

    let sameDocumentNav =
        nav.replacingOccurrences(of: #"<base href="toc/"/>"#, with: "")
        .replacingOccurrences(of: "../text/", with: "text/")
        .replacingOccurrences(of: "https://example.com/", with: "#toc")
    let sameDocument = try EPUB(data: makeEPUB(navigationXHTML: sameDocumentNav, chapterXHTML: chapterXHTML))
    let anchor = try #require(sameDocument.tableOfContents().last)
    #expect(anchor.href == "#toc")
    #expect(anchor.target?.resource?.id == "nav")
    #expect(anchor.target?.fragment == "toc")
}

@Test func recoveryReportsMissingManifestFilesAndUnresolvedSpineEntries() throws {
    let opf = package.replacingOccurrences(of: #"idref="ch1""#, with: #"idref="missing""#)
    let data = try makeEPUB(opf: opf, omit: ["art/café.svg"])
    let rescued = try EPUB(data: data, mode: .recovery)
    #expect(rescued.diagnostics.map(\.code) == [.missingResource, .unresolvedSpineItem])
    #expect(rescued.diagnostics.map(\.context) == ["art/café.svg", "missing"])
    #expect(throws: EPUB.Failure.invalidBook(rescued.diagnostics)) { try EPUB(data: data) }
    #expect(throws: EPUB.Failure.invalidBook(rescued.diagnostics)) { try rescued.data() }
}

@Test func remoteResourcesAreExposedAsReferencesAndNeverFetched() throws {
    let remote = "https://example.com/cover.svg"
    let opf = package.replacingOccurrences(of: "../art/caf%C3%A9.svg", with: remote)
    let book = try EPUB(data: makeEPUB(opf: opf, omit: ["art/café.svg"]))
    #expect(book.coverImage?.location == .remote(href: remote))
    #expect(throws: EPUB.Failure.remoteResource(remote)) { try book.resourceData(id: "cover") }
}

@Test func keepsEncryptedBytesOpaqueAndRejectsEditsToSignedPublications() throws {
    let encryption = """
        <encryption xmlns="urn:oasis:names:tc:opendocument:xmlns:container">
          <EncryptedData xmlns="http://www.w3.org/2001/04/xmlenc#">
            <CipherData><CipherReference URI="art/caf%C3%A9.svg"/></CipherData>
          </EncryptedData>
        </encryption>
        """
    var encrypted = try EPUB(data: makeEPUB(extras: [("META-INF/encryption.xml", encryption)]))
    #expect(throws: EPUB.Failure.encryptedResource("art/café.svg")) {
        try encrypted.resourceData(id: "cover")
    }
    try encrypted.replaceTitle(with: "Иллюстрированное издание")
    let archive = try Archive(data: encrypted.data(), accessMode: .read)
    #expect(try extract("art/café.svg", from: archive) == Data(cover.utf8))
    #expect(try extract("META-INF/encryption.xml", from: archive) == Data(encryption.utf8))

    var signed = try EPUB(data: makeEPUB(extras: [("META-INF/signatures.xml", "<signatures/>")]))
    #expect(throws: EPUB.Failure.signedPublication) { try signed.replaceTitle(with: "Другая книга") }
    #expect(signed.title == "Старое название")
}

@Test func createsEPUB3FromPreparedResources() throws {
    let book = try makeNewEPUB3()
    let output = try book.data()
    let reopened = try EPUB(data: output)
    #expect(reopened.version == .epub3)
    #expect(reopened.title == "Издание <EPUB> & текст")
    #expect(reopened.metadata.authors == ["Анна Иванова"])
    #expect(reopened.packagePath == "package.opf")
    #expect(reopened.coverImage?.location == .archive(path: "art/café.svg"))
    #expect(reopened.navigationDocument?.id == "nav")
    #expect(try reopened.tableOfContents().first?.children.first?.title == "Первая глава")
    #expect(try reopened.resourceData(id: "chapter") == Data(chapter.utf8))
    #expect(reopened.readingOrder.map(\.resourceID) == ["chapter", "nav"])
    #expect(reopened.readingOrder.map(\.isLinear) == [true, false])
}

@Test(arguments: [["Text/a.css", "text/b.css"], ["café/a.css", "cafe\u{301}/b.css"]])
func rejectsConflictingEPUBResourcePaths(paths: [String]) {
    let assets = [
        EPUB.Asset(id: "a", mediaType: .css, source: .file(path: paths[0], data: Data())),
        EPUB.Asset(id: "b", mediaType: .css, source: .file(path: paths[1], data: Data())),
    ]
    #expect(throws: EPUB.CreationError.duplicatePath(paths[1])) {
        try EPUB(
            version: .epub3,
            title: "Книга",
            language: "ru",
            identifier: "book",
            assets: assets,
            readingOrder: [.init(resourceID: "a")],
            navigationID: "a"
        )
    }
}

#if os(macOS) || os(Linux)
    @Test(.enabled(if: ProcessInfo.processInfo.environment["SWIFT_EBOOK_EPUBCHECK"] != nil), arguments: [false, true])
    func epub3OutputPassesEPUBCheck(created: Bool) throws {
        let validatorPath = try #require(ProcessInfo.processInfo.environment["SWIFT_EBOOK_EPUBCHECK"])
        let folder = try epubTestDirectory()
        defer { try? FileManager.default.removeItem(at: folder) }
        let output = folder.appendingPathComponent("book.epub")
        var book = try created ? makeNewEPUB3() : EPUB(data: makeEPUB())
        if !created { try book.replaceTitle(with: "Проверка EPUB") }
        try book.write(to: output)

        let validator = Process()
        validator.executableURL = URL(fileURLWithPath: validatorPath)
        validator.arguments = [output.path]
        try validator.run()
        validator.waitUntilExit()
        #expect(validator.terminationStatus == 0)
    }
#endif

private func makeNewEPUB3() throws -> EPUB {
    try EPUB(
        version: .epub3,
        title: "Издание <EPUB> & текст",
        language: "ru",
        identifier: "urn:uuid:daa7abcd-a147-4be1-9fd0-e57098cbf325",
        authors: ["Анна Иванова"],
        assets: [
            .init(
                id: "chapter",
                mediaType: .xhtml,
                source: .file(path: "OPS/text/chapter.xhtml", data: Data(chapter.utf8))
            ),
            .init(
                id: "nav",
                mediaType: .xhtml,
                source: .file(path: "OPS/nav.xhtml", data: Data(navigation.utf8))
            ),
            .init(id: "cover", mediaType: .svg, source: .file(path: "art/café.svg", data: Data(cover.utf8))),
            .init(
                id: "css",
                mediaType: .css,
                source: .file(path: "OPS/styles/main.css", data: Data("p { color: black; }".utf8))
            ),
        ],
        readingOrder: [.init(resourceID: "chapter"), .init(resourceID: "nav", isLinear: false)],
        navigationID: "nav",
        coverImageID: "cover"
    )
}

private func makeEPUB(
    opf: String = package,
    navigationXHTML: String = navigation,
    chapterXHTML: String = chapter,
    omit: Set<String> = [],
    extras: [(String, String)] = []
) throws -> Data {
    let entries =
        [
            ("mimetype", "application/epub+zip"), ("META-INF/container.xml", container), ("OPS/book.opf", opf),
            ("OPS/nav.xhtml", navigationXHTML), ("OPS/text/chapter.xhtml", chapterXHTML),
            ("art/café.svg", cover), ("OPS/styles/main.css", "p { color: black; }"),
        ] + extras
    return try makeEPUBArchive(entries.filter { !omit.contains($0.0) }.map { ($0.0, Data($0.1.utf8)) })
}

@Test func addingPortableChaptersPreservesNestedPackageAndReusesExternalFolder() throws {
    let source = try EPUB(data: makeEPUB())
    let svg = try source.resourceData(id: "cover")
    let revised =
        try source
        .addingChapter(
            id: "next",
            title: "Next",
            blocks: [
                .image(data: svg, attributes: ["class": "map"]),
                .paragraph([.text("Read"), .footnote("Reference")]),
            ]
        )
        .addingIllustration(data: Data([255, 216, 255]), to: "ch1")
        .addingStylesheet(".map { width: 80% }", to: "ch1")
    let reopened = try EPUB(data: revised.data(), linkValidation: .onOpen)
    #expect(reopened.packagePath == source.packagePath)
    #expect(reopened.titles == source.titles)
    #expect(reopened.contributors == source.contributors)
    #expect(reopened.coverImage?.id == "cover")
    #expect(reopened.resources.filter { $0.publicationMediaType == .svg }.count == 1)
    let added = String(decoding: try reopened.resourceData(id: "next"), as: UTF8.self)
    #expect(added.contains("src=\"../art/caf%C3%A9.svg\""))
    let original = String(decoding: try reopened.resourceData(id: "ch1"), as: UTF8.self)
    #expect(original.contains("src=\"../images/ch1-image-1.jpg\""))
    #expect(original.contains("href=\"../styles/style-1.css\""))
    #expect(try reopened.tableOfContents().first?.children.first?.title == "Первая глава")
}

@Test func autoChapterIDSkipsUnlistedFilesAndMetadataInNestedPackage() throws {
    let source = try EPUB(
        data: makeEPUB(
            opf: package.replacingOccurrences(of: "main-title", with: "chapter-1"),
            extras: [("OPS/text-chapter-2.xhtml", "unlisted")]
        )
    )
    let book = try source.addingChapter(title: "Next", blocks: [.paragraph("Start")])
    #expect(
        book.resources.first(where: { $0.id == "chapter-3" })?.location == .archive(path: "OPS/text-chapter-3.xhtml")
    )
    #expect(try book.tableOfContents().last?.title == "Next")
}
