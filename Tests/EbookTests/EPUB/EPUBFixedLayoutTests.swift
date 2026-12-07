import EBOOKCore
import EPUB
import Foundation
import Testing
import ZIPFoundation

@Test(arguments: [true, false])
func createsAndResavesEPUB3WithFixedLayout(mixed: Bool) throws {
    let created = try layoutBook(mixed: mixed)
    let source = try created.data()
    let directory = try epubTestDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let url = directory.appendingPathComponent("layout.epub")
    try source.write(to: url)
    var opened = try EPUB(contentsOf: url, fixedLayoutValidation: .onOpen)
    #expect(opened.rendition == .init(layout: .prePaginated, orientation: .landscape, spread: .both))
    #expect(opened.pageProgressionDirection == .rightToLeft)
    #expect(opened.readingOrder.map(\.resourceID) == (mixed ? ["intro", "right", "left"] : ["right", "left"]))

    let right = try #require(opened.readingOrder.first { $0.resourceID == "right" })
    let left = try #require(opened.readingOrder.first { $0.resourceID == "left" })
    let settings = opened.effectiveRendition(for: right)
    #expect(settings.layout == .prePaginated)
    #expect(settings.orientation == .portrait)
    #expect(settings.spread == .both)
    #expect(settings.pagePlacement == .right)
    #expect(settings.pageProgressionDirection == .rightToLeft)
    #expect(opened.effectiveRendition(for: left).orientation == .landscape)
    #expect(opened.effectiveRendition(for: left).pagePlacement == .left)
    #expect(try opened.fixedLayoutDimensions(for: right) == .xhtml(.init(width: .pixels(800.5), height: .pixels(1200))))
    #expect(try opened.fixedLayoutDimensions(for: left) == .svg(.init(minX: -12.5, minY: 2, width: 800, height: 1200)))
    if mixed {
        let intro = try #require(opened.readingOrder.first)
        #expect(opened.effectiveRendition(for: intro).layout == .reflowable)
        #expect(opened.effectiveRendition(for: intro).spread == .singlePage)
        #expect(try opened.fixedLayoutDimensions(for: intro) == nil)
    }

    try opened.replaceTitle(with: "A new title")
    try opened.write(to: url)
    let result = try Data(contentsOf: url)
    let reopened = try EPUB(data: result, fixedLayoutValidation: .onOpen)
    #expect(reopened.title == "A new title")
    #expect(reopened.rendition == opened.rendition)
    #expect(reopened.pageProgressionDirection == opened.pageProgressionDirection)
    #expect(reopened.readingOrder == opened.readingOrder)
    #expect(reopened.resources == opened.resources)
    #expect(try reopened.tableOfContents() == opened.tableOfContents())

    let before = try Archive(data: source, accessMode: .read)
    let after = try Archive(data: result, accessMode: .read)
    for entry in before where entry.path != reopened.packagePath {
        #expect(try extract(entry.path, from: after) == extract(entry.path, from: before))
    }
}

@Test func readsRenditionVocabularyAliasesAndViewportDeviceDimensions() throws {
    let original = try layoutBook().data()
    let source = try rewriteLayoutFixture(
        original,
        entries: [
            "package.opf": {
                $0.replacingOccurrences(
                    of: "unique-identifier=",
                    with:
                        #"prefix="fxl: http://www.idpf.org/vocab/rendition/#" unique-identifier="#
                )
                .replacingOccurrences(of: #"property="rendition:layout""#, with: #"property="fxl:layout""#)
                .replacingOccurrences(of: "rendition:page-spread-left", with: "fxl:page-spread-left page-spread-left")
            },
            "pages/right.xhtml": { _ in
                layoutXHTML(viewport: "width = device-width; height= device-height initial-scale=1")
            },
        ]
    )
    let opened = try EPUB(data: source, fixedLayoutValidation: .onOpen)
    let left = try #require(opened.readingOrder.first { $0.resourceID == "left" })
    let right = try #require(opened.readingOrder.first { $0.resourceID == "right" })
    #expect(opened.rendition.layout == .prePaginated)
    #expect(left.properties == ["fxl:page-spread-left", "page-spread-left"])
    #expect(left.pagePlacement == .left)
    #expect(try opened.fixedLayoutDimensions(for: right) == .xhtml(.init(width: .device, height: .device)))
}

@Test func diagnosesConflictingRenditionDeclarationsDuringOpening() throws {
    let source = try rewriteLayoutFixture(
        layoutBook().data(),
        entries: [
            "package.opf": {
                $0.replacingOccurrences(
                    of: "</metadata>",
                    with:
                        #"<meta property="rendition:layout">reflowable</meta></metadata>"#
                )
                .replacingOccurrences(
                    of: "rendition:page-spread-right",
                    with:
                        "rendition:page-spread-right page-spread-left"
                )
                .replacingOccurrences(
                    of: #"page-progression-direction="rtl""#,
                    with: #"page-progression-direction="up""#
                )
            }
        ]
    )
    let recovered = try EPUB(data: source, mode: .recovery)
    #expect(recovered.rendition.layout == .prePaginated)
    #expect(recovered.diagnostics.map(\.code) == [.conflictingRendition, .invalidRendition, .conflictingRendition])
    #expect(
        recovered.diagnostics.map(\.context) == [
            "metadata/rendition:layout", "spine/@page-progression-direction", "spine/right/page-spread",
        ]
    )
    #expect(throws: EPUB.Failure.invalidBook(recovered.diagnostics)) { try EPUB(data: source) }
    #expect(throws: EPUB.Failure.invalidBook(recovered.diagnostics)) { try recovered.data() }
}

@Test func defersInvalidPageDimensionsAndRejectsThemBeforeWriting() throws {
    let source = try rewriteLayoutFixture(
        layoutBook().data(),
        entries: [
            "pages/right.xhtml": { _ in layoutXHTML(viewport: "width=800, width=900, height=1200") },
            "pages/left.svg": { $0.replacingOccurrences(of: #" viewBox="-12.5,2 8e2,1200""#, with: "") },
        ]
    )
    let opened = try EPUB(data: source)
    #expect(opened.diagnostics.isEmpty)
    let diagnostics = opened.fixedLayoutDiagnostics()
    #expect(diagnostics.map(\.code) == [.invalidFixedLayoutDimensions, .missingFixedLayoutDimensions])
    #expect(diagnostics.map(\.context) == ["right", "left"])
    #expect(throws: EPUB.Failure.invalidBook(diagnostics)) {
        try EPUB(data: source, fixedLayoutValidation: .onOpen)
    }
    let recovered = try EPUB(data: source, mode: .recovery, fixedLayoutValidation: .onOpen)
    #expect(recovered.fixedLayoutDiagnostics() == diagnostics)
    #expect(throws: EPUB.Failure.invalidBook(diagnostics)) { try recovered.data() }
    #expect(throws: EPUB.Failure.self) { try layoutBook(viewport: "height=1200") }
}

@Test func usesFirstViewportAndResolvesFixedLayoutFallback() throws {
    let source = try rewriteLayoutFixture(
        layoutBook().data(),
        entries: [
            "package.opf": {
                $0.replacingOccurrences(
                    of: "<manifest>",
                    with:
                        #"<manifest><item id="foreign" href="pages/right.txt" media-type="text/plain" fallback="right"/>"#
                )
                .replacingOccurrences(of: #"idref="right""#, with: #"idref="foreign""#)
            },
            "pages/right.xhtml": {
                $0.replacingOccurrences(
                    of: "</head>",
                    with:
                        #"<meta name="viewport" content="width=1, height=1"/></head>"#
                )
            },
        ],
        extra: [("pages/right.txt", Data("Alternate presentation".utf8))]
    )
    let book = try EPUB(data: source, fixedLayoutValidation: .onOpen)
    let item = try #require(book.readingOrder.first { $0.resourceID == "foreign" })
    #expect(try book.fixedLayoutDimensions(for: item) == .xhtml(.init(width: .pixels(800.5), height: .pixels(1200))))
}

#if os(macOS) || os(Linux)
    @Test(.enabled(if: ProcessInfo.processInfo.environment["SWIFT_EBOOK_EPUBCHECK"] != nil), arguments: [true, false])
    func fixedLayoutEPUB3PassesEPUBCheck(mixed: Bool) throws {
        let validatorPath = try #require(ProcessInfo.processInfo.environment["SWIFT_EBOOK_EPUBCHECK"])
        let directory = try epubTestDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let book = try layoutBook(mixed: mixed)
        let output = directory.appendingPathComponent("layout.epub")
        try book.write(to: output)
        var reopened = try EPUB(contentsOf: output)
        try reopened.replaceTitle(with: "New title")
        let edited = directory.appendingPathComponent("edited.epub")
        try reopened.write(to: edited)
        for url in [output, edited] {
            let validator = Process()
            validator.executableURL = URL(fileURLWithPath: validatorPath)
            validator.arguments = [url.path]
            try validator.run()
            validator.waitUntilExit()
            #expect(validator.terminationStatus == 0)
        }
    }
#endif

private func layoutBook(mixed: Bool = true, viewport: String = "width=800.5, height=1200") throws -> EPUB {
    let right = layoutXHTML(viewport: viewport)
    let assets: [EPUB.Asset] = [
        .init(
            id: "right",
            mediaType: .xhtml,
            source: .file(path: "pages/right.xhtml", data: Data(right.utf8))
        ),
        .init(id: "left", mediaType: .svg, source: .file(path: "pages/left.svg", data: Data(layoutSVG.utf8))),
        .init(
            id: "intro",
            mediaType: .xhtml,
            source: .file(path: "pages/intro.xhtml", data: Data(layoutIntro.utf8))
        ),
        .init(
            id: "nav",
            mediaType: .xhtml,
            source: .file(path: "nav.xhtml", data: Data(layoutNav(mixed: mixed).utf8))
        ),
        .init(
            id: "css",
            mediaType: .css,
            source: .file(path: "book.css", data: Data("body { margin: 0; }".utf8))
        ),
    ]
    let intro: [EPUB.SpineItem] =
        mixed
        ? [
            .init(
                resourceID: "intro",
                rendition: .init(layout: .reflowable),
                pagePlacement: .center
            )
        ] : []
    return try EPUB(
        version: .epub3,
        title: "Fixed layout",
        language: "en",
        identifier: "urn:uuid:d59f8eda-8003-4995-aff9-39ccaac76b5e",
        assets: mixed ? assets : assets.filter { $0.id != "intro" },
        readingOrder: intro + [
            .init(resourceID: "right", rendition: .init(orientation: .portrait), pagePlacement: .right),
            .init(resourceID: "left", pagePlacement: .left),
        ],
        navigationID: "nav",
        rendition: .init(layout: .prePaginated, orientation: .landscape, spread: .both),
        pageProgressionDirection: .rightToLeft
    )
}

private func layoutXHTML(viewport: String) -> String {
    """
    <html xmlns="http://www.w3.org/1999/xhtml" xml:lang="en">
      <head><title>Right page</title><meta name="viewport" content="\(viewport)"/>
        <link rel="stylesheet" href="../book.css"/></head>
      <body><h1>Right page</h1></body>
    </html>
    """
}

private let layoutSVG = """
    <svg xmlns="http://www.w3.org/2000/svg" version="1.1" viewBox="-12.5,2 8e2,1200">
      <title>Left page</title><rect width="400" height="600" fill="teal"/>
    </svg>
    """

private let layoutIntro = """
    <html xmlns="http://www.w3.org/1999/xhtml" xml:lang="en">
      <head><title>Introduction</title></head><body><h1>Introduction</h1><p>Reflowable text.</p></body>
    </html>
    """

private func layoutNav(mixed: Bool) -> String {
    let intro = mixed ? #"<li><a href="pages/intro.xhtml">Introduction</a></li>"# : ""
    return """
        <html xmlns="http://www.w3.org/1999/xhtml" xmlns:epub="http://www.idpf.org/2007/ops" xml:lang="en">
          <head><title>Contents</title></head><body><nav epub:type="toc"><h1>Contents</h1><ol>
            \(intro)<li><a href="pages/right.xhtml">Right page</a></li><li><a href="pages/left.svg">Left page</a></li>
          </ol></nav></body>
        </html>
        """
}

private func rewriteLayoutFixture(
    _ data: Data,
    entries: [String: (String) -> String],
    extra: [(String, Data)] = []
) throws -> Data {
    let archive = try Archive(data: data, accessMode: .read)
    return try makeEPUBArchive(
        archive.map { entry in
            let input = try extract(entry.path, from: archive)
            guard let replace = entries[entry.path] else { return (entry.path, input) }
            return (entry.path, Data(replace(String(decoding: input, as: UTF8.self)).utf8))
        } + extra
    )
}

@Test
func generatesXHTMLViewportAndNavigationFromContentDocument() throws {
    let viewport = EPUB.XHTMLViewport(width: .pixels(800.5), height: .device)
    let builder = EPUB.Builder(title: "Atlas", language: .english)
    builder.rendition = .init(layout: .prePaginated)
    builder.addContentDocument(
        .init(
            id: "map",
            title: "Map",
            blocks: [.init(.heading(level: 1), content: [.text("Expedition map")])],
            viewport: viewport
        )
    )

    let book = try EPUB(data: builder.build().data(), fixedLayoutValidation: .onOpen)
    let page = try #require(book.readingOrder.first)
    #expect(try book.fixedLayoutDimensions(for: page) == .xhtml(viewport))
    #expect(try book.tableOfContents().first?.title == "Map")
}
