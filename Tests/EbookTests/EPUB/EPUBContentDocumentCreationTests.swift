import EBOOKCore
import EPUB
import Foundation
import Testing
import ZIPFoundation

@Test(arguments: [EPUB.Version.epub2, .epub3])
func buildsEPUBFromChaptersCoverAndResources(version: EPUB.Version) throws {
    let book = try makeChapterBook(version: version)
    let reopened = try EPUB(data: book.data())
    #expect(reopened.version == version)
    #expect(reopened.title == "A book & its notes")
    #expect(reopened.metadata.authors == ["Author"])
    #expect(reopened.identifier == "urn:uuid:319154c3-e485-467d-919c-d8fd26a2580a")

    let order = reopened.readingOrder
    #expect(order.map(\.resourceID) == ["cover-page", "глава", "notes"])
    #expect(order.map(\.isLinear) == [true, true, false])
    let contents = try reopened.tableOfContents()
    #expect(contents.map(\.title) == ["A chapter <one>", "Notes"])
    #expect(contents.map(\.href) == ["text-%D0%B3%D0%BB%D0%B0%D0%B2%D0%B0.xhtml", "text-notes.xhtml"])

    let chapter = try reopened.xhtml(resourceID: "глава")
    #expect(chapter.stylesheets == ["styles/book.css"])
    #expect(chapter.blocks.first?.kind == .heading(level: 1))
    #expect(chapter.blocks.first?.plainText == "A chapter <one>")
    let paragraph = try #require(chapter.blocks.dropFirst().first)
    #expect(paragraph.content.contains(.bold([.text("bold and "), .italic([.text("italic")])])))

    let link = RichText.link(to: "text-notes.xhtml#note-1", [.text("[1]")])
    #expect(paragraph.content.contains(link))
    let note = try #require(reopened.xhtml(resourceID: "notes").blocks.last)
    #expect(note.attributes["id"] == "note-1")
    #expect(note.plainText == "Text of the note.")

    #expect(reopened.coverImage?.location == .archive(path: "media/cover.png"))
    let cover = try reopened.xhtml(resourceID: "cover-page")
    #expect(
        cover.blocks.first?.content == [
            .element(.init(.image, attributes: ["src": "media/cover.png", "alt": "A cover"]))
        ]
    )
    #expect(try reopened.resourceData(id: "illustration") == coverPNG())
    if version == .epub2 {
        #expect(reopened.guide.contains(.init(type: "cover", href: "cover.xhtml")))
    } else {
        let nav = try #require(reopened.navigationDocument)
        #expect(try reopened.xhtml(resourceID: nav.id).title == "Table of contents")
        #expect(reopened.packageMetadata.entries.filter { $0.kind == .legacy("cover") }.map(\.value) == ["cover-image"])
    }
}

@Test func epub3LinksAnNCXWithRebasedChapterAndSectionURLs() throws {
    let nav = """
        <html xmlns="http://www.w3.org/1999/xhtml" xmlns:epub="http://www.idpf.org/2007/ops" xml:lang="en">
        <head><title>Contents</title></head><body><nav epub:type="toc"><ol>
          <li><span>Part One</span><ol><li><a href="../text/caf%C3%A9.xhtml">Chapter &amp; title</a><ol>
            <li><a href="../text/caf%C3%A9.xhtml#details">Details</a></li>
          </ol></li></ol></li>
        </ol></nav></body></html>
        """
    let chapter = """
        <html xmlns="http://www.w3.org/1999/xhtml" xml:lang="en">
        <head><title>Chapter</title></head><body><p id="details">Details</p></body></html>
        """
    let book = try EPUB(
        version: .epub3,
        title: "Book",
        language: "en",
        identifier: "urn:example:book",
        assets: [
            .init(
                id: "nav",
                mediaType: .xhtml,
                source: .file(path: "OPS/nav/toc.xhtml", data: Data(nav.utf8))
            ),
            .init(
                id: "ncx",
                mediaType: .xhtml,
                source: .file(path: "OPS/text/café.xhtml", data: Data(chapter.utf8))
            ),
            .init(id: "css", mediaType: "text/css", source: .file(path: "TOC.NCX/style.css", data: Data("p {}".utf8))),
        ],
        readingOrder: [.init(resourceID: "ncx")],
        navigationID: "nav",
        pageProgressionDirection: .rightToLeft
    )

    let archive = try Archive(data: book.data(), accessMode: .read)
    let package = try PublicationXML(data: extract("package.opf", from: archive)).root
    let spine = try #require(package.first("spine", in: XMLNamespace.opf))
    let ncxID = try #require(spine.attributes["toc"])
    let ncxResource = try #require(book.resources.first { $0.id == ncxID })
    #expect(spine.attributes["page-progression-direction"] == "rtl")
    #expect(package.attributes["version"] == "3.0")
    #expect(book.navigationDocument?.id == "nav")
    #expect(ncxID != "ncx")
    #expect(ncxResource.mediaType == MediaType.ncx)
    #expect(ncxResource.location == .archive(path: "toc-2.ncx"))
    #expect(try book.tableOfContents().first?.title == "Part One")

    let ncx = try PublicationXML(data: book.resourceData(id: ncxID)).root
    let namespace = XMLNamespace.ncx
    let metadata = ncx.first("head", in: namespace)?.all("meta", in: namespace) ?? []
    #expect(metadata.first { $0.attributes["name"] == "dtb:uid" }?.attributes["content"] == book.identifier)
    #expect(metadata.first { $0.attributes["name"] == "dtb:depth" }?.attributes["content"] == "2")
    let point = try #require(ncx.first("navMap", in: namespace)?.first("navPoint", in: namespace))
    #expect(point.first("navLabel", in: namespace)?.first("text", in: namespace)?.text == "Chapter & title")
    #expect(point.first("content", in: namespace)?.attributes["src"] == "OPS/text/caf%C3%A9.xhtml")
    #expect(
        point.first("navPoint", in: namespace)?.first("content", in: namespace)?.attributes["src"]
            == "OPS/text/caf%C3%A9.xhtml#details"
    )
    let edited = try book.edit { editor in
        let updated = nav.replacingOccurrences(of: ">Details</a>", with: ">More details</a>")
        try editor.replaceResourceData(id: "nav", with: Data(updated.utf8))
    }
    let updatedNCX = try PublicationXML(data: edited.resourceData(id: ncxID)).root
    let updatedPoint = updatedNCX.first("navMap", in: namespace)?.first("navPoint", in: namespace)?
        .first("navPoint", in: namespace)
    #expect(updatedPoint?.first("navLabel", in: namespace)?.first("text", in: namespace)?.text == "More details")

    #if os(macOS) || os(Linux)
        if let validatorPath = ProcessInfo.processInfo.environment["SWIFT_EBOOK_EPUBCHECK"] {
            let folder = try epubTestDirectory()
            defer { try? FileManager.default.removeItem(at: folder) }
            let url = folder.appendingPathComponent("legacy-navigation.epub")
            try edited.write(to: url)
            try validateWithEPUBCheck(url, using: validatorPath)
        }
    #endif
}

@Test func explicitChapterHeadingAndLinksSurviveChapterReordering() throws {
    let second = EPUB.XHTMLContentDocument(
        id: "second",
        title: "Second",
        blocks: [.init(.heading(level: 2), content: [.text("Own heading")])]
    )
    let first = EPUB.XHTMLContentDocument(
        id: "first",
        title: "First",
        blocks: [.init(content: [.link(to: second.href, [.text("Next")])])]
    )
    let original = try EPUB(version: .epub3, title: "Book", language: "en", contentDocuments: [first, second])
    let reordered = try EPUB(version: .epub3, title: "Book", language: "en", contentDocuments: [second, first])

    #expect(try original.resourceData(id: "first") == reordered.resourceData(id: "first"))
    #expect(try original.tableOfContents().map(\.href) == [first.href, second.href])
    #expect(try reordered.tableOfContents().map(\.href) == [second.href, first.href])
    #expect(try reordered.xhtml(resourceID: "second").blocks.map(\.plainText) == ["Own heading"])
}

@Test func projectsStandaloneImagesInDocumentOrderWithoutDuplicatingInlineImages() throws {
    let html = """
        <html xmlns="http://www.w3.org/1999/xhtml"><head><title>Image order</title></head>
        <body>
          <h1>Title</h1>
          <section><img src="../images/front.jpg" alt="First image" class="plate" width="600"/></section>
          <p>Illustrated text <img src="../images/inline.jpg" alt="Inline image"/></p>
          <div><img src="../images/end.jpg" alt=""/></div>
          <template><img src="../images/template.jpg" alt="Template"/></template>
        </body></html>
        """
    let document = try EPUB.XHTMLDocument(data: Data(html.utf8))
    let heading = TextBlock(.heading(level: 1), content: [.text("Title")])
    let paragraph = TextBlock(content: [
        .text("Illustrated text "),
        .element(.init(.image, attributes: ["src": "../images/inline.jpg", "alt": "Inline image"])),
    ])
    #expect(document.blocks == [heading, paragraph])
    #expect(
        document.contentBlocks == [
            .text(heading),
            .image(
                .init(
                    source: "../images/front.jpg",
                    alternativeText: "First image",
                    attributes: ["class": "plate", "width": "600"]
                )
            ),
            .text(paragraph),
            .image(.init(source: "../images/end.jpg")),
        ]
    )
}

@Test func exposesTheXHTMLBodyTreeWithoutChangingBlockProjections() throws {
    let html = """
        <html xmlns="http://www.w3.org/1999/xhtml"><head><title>Mixed content</title></head>
        <body id="page"><div class="intro">Before &amp; around <span xml:lang="en"><em>italic</em></span> after<hr id="separator"/><p>Paragraph</p></div></body></html>
        """
    let document = try EPUB.XHTMLDocument(data: Data(html.utf8))
    #expect(document.body.localName == "body")
    #expect(document.body.namespace == "http://www.w3.org/1999/xhtml")
    #expect(document.body.attributes == ["id": "page"])
    try #require(document.body.children.count == 1)
    guard case let .element(div) = document.body.children[0] else {
        Issue.record("Expected a div in the body")
        return
    }
    #expect(div.localName == "div")
    #expect(div.attributes == ["class": "intro"])
    try #require(div.children.count == 5)
    #expect(div.children[0] == .text("Before & around "))
    #expect(div.children[2] == .text(" after"))
    guard case let .element(span) = div.children[1], case let .element(hr) = div.children[3],
        case let .element(paragraph) = div.children[4], case let .element(em)? = span.children.first
    else {
        Issue.record("Expected a span with nested emphasis, a separator and a paragraph")
        return
    }
    #expect(span.localName == "span")
    #expect(span.attributes == ["xml:lang": "en"])
    #expect(span.children.count == 1)
    #expect(em.localName == "em")
    #expect(em.children == [.text("italic")])
    #expect(hr.localName == "hr")
    #expect(hr.attributes == ["id": "separator"])
    #expect(hr.children.isEmpty)
    #expect(paragraph.localName == "p")
    #expect(paragraph.children == [.text("Paragraph")])

    let block = TextBlock(content: [.text("Paragraph")])
    #expect(document.blocks == [block])
    #expect(document.contentBlocks == [.text(block)])
}

@Test(arguments: [EPUB.Version.epub2, .epub3])
func writesAnImageOnlyChapterAndPreservesItsPlaceInTheSpine(version: EPUB.Version) throws {
    var book = try makeBookWithImagePage(version: version)
    try book.replaceTitle(with: "A new title")
    let reopened = try EPUB(data: book.data(), linkValidation: .onOpen)
    #expect(reopened.title == "A new title")
    #expect(reopened.readingOrder.map(\.resourceID) == ["intro", "plate", "end", "footnotes"])
    #expect(try reopened.tableOfContents().map(\.title) == ["Introduction", "Plate", "Conclusion"])
    let imagePage = try reopened.xhtml(resourceID: "plate")
    let image = try #require(standaloneImage(in: imagePage))
    #expect(imagePage.title == "Plate")
    #expect(imagePage.contentBlocks == [.image(image)])
    #expect(imagePage.blocks.isEmpty)
    #expect(image.source == "media/plate-one.png")
    #expect(image.alternativeText == "An illustration & a caption")
    #expect(image.attributes == ["id": "note-ref", "class": "plate"])
    let resource = try #require(try reopened.resource(for: image, from: "plate"))
    #expect(resource.location == .archive(path: "media/plate-one.png"))
    #expect(try reopened.resourceData(id: resource.id) == coverPNG())
    #expect(try reopened.xhtml(resourceID: "plate").data == book.xhtml(resourceID: "plate").data)

    // Generating a note reference must leave the authored image ID available for links.
    let intro = String(decoding: try reopened.resourceData(id: "intro"), as: UTF8.self)
    #expect(intro.contains(#"id="note-ref-2""#))
    #expect(intro.contains("text-plate.xhtml#note-ref"))
}

@Test func resolvesImagePathsRelativeToAnXHTMLBaseAndLeavesExternalReferencesAvailable() throws {
    let page = try EPUB.XHTMLDocument(
        data: Data(
            """
            <html xmlns="http://www.w3.org/1999/xhtml"><head>
              <title>Image</title><base href="../media/"/>
            </head><body><div><img src="plate%20one.png" alt="Plate"/></div></body></html>
            """.utf8
        )
    )
    let navigation = try EPUB.XHTMLDocument(
        data: Data(
            """
            <html xmlns="http://www.w3.org/1999/xhtml" xmlns:epub="http://www.idpf.org/2007/ops">
            <head><title>Contents</title></head>
            <body><nav epub:type="toc"><ol><li><a href="text/plate.xhtml">Plate</a></li></ol></nav></body></html>
            """.utf8
        )
    )
    let book = try EPUB(
        version: .epub3,
        title: "Book",
        language: "en",
        identifier: "book",
        assets: [
            .init(id: "plate", path: "text/plate.xhtml", xhtml: page),
            .init(id: "nav", path: "nav.xhtml", xhtml: navigation, properties: ["nav"]),
            .init(
                id: "image",
                mediaType: .png,
                source: .file(path: "media/plate one.png", data: try coverPNG())
            ),
        ],
        readingOrder: [.init(resourceID: "plate")],
        navigationID: "nav"
    )

    let image = try #require(standaloneImage(in: book.xhtml(resourceID: "plate")))
    #expect(try book.resource(for: image, from: "plate")?.id == "image")
    let remote = EPUB.XHTMLDocument.Image(source: "https://example.org/art.png")
    #expect(try book.resource(for: remote, from: "plate") == nil)
    #expect(remote.source == "https://example.org/art.png")
}

@Test(arguments: [EPUB.Version.epub2, .epub3])
func roundTripsListAndTableStructureInXHTMLAndEPUB(version: EPUB.Version) throws {
    let (source, blocks) = try makeStructuredChapter(version: version)
    var book = source
    try book.replaceTitle(with: "New title")
    let reopened = try EPUB(data: book.data(), linkValidation: .onOpen)
    #expect(source.title == "Structured publication")
    #expect(reopened.title == "New title")
    let document = try reopened.xhtml(resourceID: "structures")
    #expect(document.contentBlocks == blocks)
    #expect(document.blocks.map(\.plainText) == ["Before", "Nested paragraph", "Table paragraph", "After"])
    #expect(try reopened.resourceData(id: "structures") == book.resourceData(id: "structures"))
    let table = try #require(
        document.contentBlocks.compactMap { block -> EPUB.XHTMLDocument.Table? in
            if case let .table(table) = block { return table }
            return nil
        }.first
    )
    let group = try #require(
        table.parts.compactMap { part -> EPUB.XHTMLDocument.Table.Section? in
            if case let .section(section) = part, section.kind == .body { return section }
            return nil
        }.first
    )
    #expect(group.rows.first?.cells.first?.rowSpan == 2)
    #expect(
        table.parts.map(visiblePart)
            == (version == .epub2
                ? ["caption", "colgroup", "thead", "tfoot", "tbody"]
                : ["caption", "colgroup", "thead", "tbody", "tfoot"])
    )
}

@Test func parsesListsAndTablesFromExistingXHTMLAndKeepsLegacyTextProjection() throws {
    let html = """
        <html xmlns="http://www.w3.org/1999/xhtml"><head><title>Structures</title></head><body>
        <ul id="list"><li>Early <strong>item</strong><div><p>In a wrapper</p></div><ol><li>Nested</li></ol> late</li></ul>
        <table><caption>Legend</caption><tr><th>Header</th><td colspan="2"><p>Cell</p> with text</td></tr></table>
        </body></html>
        """
    let document = try EPUB.XHTMLDocument(data: Data(html.utf8))
    #expect(document.blocks.map(\.plainText) == ["In a wrapper", "Cell"])
    guard case let .list(list)? = document.contentBlocks.first,
        case let .item(item)? = list.parts.first,
        case let .table(table)? = document.contentBlocks.last,
        case let .row(row)? = table.parts.last
    else {
        Issue.record("Expected a list item and a table row")
        return
    }
    #expect(list.attributes["id"] == "list")
    guard item.content.count == 3, case let .block(.list(nested)) = item.content[1] else {
        Issue.record("Expected a nested list between the item's text runs")
        return
    }
    #expect(nested.kind == .ordered)
    #expect(item.content.last == .inline([.text(" late")]))
    #expect(row.cells.map(\.kind) == [.header, .data])
    #expect(row.cells.last?.columnSpan == 2)
    #expect(
        row.cells.last?.content == [.block(.text(.init(content: [.text("Cell")]))), .inline([.text(" with text")])]
    )
}

@Test(arguments: [EPUB.Version.epub2, .epub3])
func resolvesNotesInTableCellsAndReservesListItemAnchors(version: EPUB.Version) throws {
    let note = Note(id: "source", blocks: [.init(content: [.text("The source.")])])
    let chapter = EPUB.XHTMLContentDocument(
        id: "references",
        title: "References",
        contentBlocks: [
            .list(
                .init(.unordered, items: [.init(content: [.inline([.text("Item")])], attributes: ["id": "note-ref"])])
            ),
            .table(.init(rows: [.init(cells: [.init(content: [.inline([note.reference()])])])])),
        ]
    )
    let book = try EPUB(version: version, title: "Notes", language: "en", contentDocuments: [chapter])
    let reopened = try EPUB(data: book.data(), linkValidation: .onOpen)
    let page = try reopened.xhtml(resourceID: "references")
    guard case let .table(table)? = page.contentBlocks.last,
        case let .row(row)? = table.parts.first,
        case let .inline(content)? = row.cells.first?.content.first,
        case let .element(link)? = content.first
    else {
        Issue.record("Expected a footnote link in the table cell")
        return
    }
    #expect(link.attributes["id"] == "note-ref-2")
    let resolved = try reopened.resolveNote(link, from: "references")
    #expect(resolved.note.blocks.first?.plainText == "The source.")
    #expect(resolved.backlinks.first?.target.anchor == "note-ref-2")
}

@Test func validatesStructuredXHTMLForTheSelectedEPUBVersion() throws {
    let group: EPUB.XHTMLDocument.Block = .list(
        .init(
            .description,
            parts: [
                .group([
                    .init(.term, content: [.inline([.text("Term")])]),
                    .init(.description, content: [.inline([.text("Meaning")])]),
                ])
            ]
        )
    )
    #expect(throws: EPUB.XHTMLDocument.Failure.invalidStructure("dl")) {
        try EPUB.XHTMLDocument(title: "List", language: "en", contentBlocks: [group], version: .epub2)
    }
    #expect(try EPUB.XHTMLDocument(title: "List", language: "en", contentBlocks: [group]).contentBlocks == [group])
    let table: EPUB.XHTMLDocument.Block = .table(
        .init(parts: [
            .row(.init(cells: [.init(content: [.inline([.text("Body")])])])),
            .section(.init(.body, rows: [.init(cells: [.init(content: [.inline([.text("More")])])])])),
        ])
    )
    #expect(throws: EPUB.XHTMLDocument.Failure.invalidStructure("table")) {
        try EPUB.XHTMLDocument(title: "Table", language: "en", contentBlocks: [table])
    }
}

@Test func rejectsDuplicateChapterIDsAndBooksWithoutLinearChapters() {
    let chapter = EPUB.XHTMLContentDocument(id: "chapter", title: "Chapter", blocks: [])
    #expect(throws: EPUB.CreationError.duplicateIdentifier("chapter")) {
        try EPUB(version: .epub3, title: "Book", language: "en", contentDocuments: [chapter, chapter])
    }
    #expect(throws: EPUB.CreationError.invalidReadingOrder("contentDocuments")) {
        try EPUB(
            version: .epub2,
            title: "Book",
            language: "en",
            contentDocuments: [.init(id: "notes", title: "Notes", blocks: [], isLinear: false)]
        )
    }
}

#if os(macOS) || os(Linux)
    @Test(
        .enabled(if: ProcessInfo.processInfo.environment["SWIFT_EBOOK_EPUBCHECK"] != nil),
        arguments: [EPUB.Version.epub2, .epub3]
    )
    func epubGeneratedFromChaptersPassesEPUBCheck(version: EPUB.Version) throws {
        let validatorPath = try #require(ProcessInfo.processInfo.environment["SWIFT_EBOOK_EPUBCHECK"])
        let folder = try epubTestDirectory()
        defer { try? FileManager.default.removeItem(at: folder) }
        let output = folder.appendingPathComponent("chapters.epub")
        try makeChapterBook(version: version).write(to: output)
        try validateWithEPUBCheck(output, using: validatorPath)

        let illustrated = folder.appendingPathComponent("illustrated.epub")
        try makeBookWithImagePage(version: version).write(to: illustrated)
        try validateWithEPUBCheck(illustrated, using: validatorPath)
        let structured = folder.appendingPathComponent("structured.epub")
        try makeStructuredChapter(version: version).0.write(to: structured)
        try validateWithEPUBCheck(structured, using: validatorPath)
    }

    private func validateWithEPUBCheck(_ url: URL, using validatorPath: String) throws {
        let validator = Process()
        validator.executableURL = URL(fileURLWithPath: validatorPath)
        validator.arguments = [url.path]
        try validator.run()
        validator.waitUntilExit()
        #expect(validator.terminationStatus == 0)
    }
#endif

private func standaloneImage(in document: EPUB.XHTMLDocument) -> EPUB.XHTMLDocument.Image? {
    for case let .image(image) in document.contentBlocks { return image }
    return nil
}

private func visiblePart(_ part: EPUB.XHTMLDocument.Table.Part) -> String {
    switch part {
    case .caption: "caption"
    case .column: "col"
    case .columnGroup: "colgroup"
    case let .section(section): section.kind.rawValue
    case .row: "tr"
    }
}

private func makeStructuredChapter(version: EPUB.Version) throws -> (EPUB, [EPUB.XHTMLDocument.Block]) {
    typealias XHTML = EPUB.XHTMLDocument
    let list = XHTML.List(
        .ordered,
        items: [
            .init(
                content: [
                    .inline([.bold([.text("First")])]),
                    .block(
                        .list(
                            .init(
                                .unordered,
                                items: [
                                    .init(content: [.block(.text(.init(content: [.text("Nested paragraph")])))])
                                ]
                            )
                        )
                    ),
                    .inline([.text(" after the nested list")]),
                ],
                attributes: ["id": "first-item"]
            )
        ],
        attributes: ["class": "steps"]
    )
    let definitions: [XHTML.List.Item] = [
        .init(.term, content: [.inline([.text("XHTML")])]),
        .init(.description, content: [.inline([.italic([.text("Extensible HTML")])])]),
    ]
    let description =
        version == .epub2
        ? XHTML.List(.description, items: definitions)
        : XHTML.List(.description, parts: [.group(definitions, attributes: ["class": "term-group"])])
    let head = XHTML.Table.Part.section(
        .init(
            .head,
            rows: [
                .init(cells: [.init(.header, content: [.inline([.text("Measurements")])], columnSpan: 2)])
            ]
        )
    )
    let body = XHTML.Table.Part.section(
        .init(
            .body,
            rows: [
                .init(cells: [
                    .init(content: [.inline([.text("Two rows")])], rowSpan: 2),
                    .init(content: [.block(.text(.init(content: [.text("Table paragraph")])))]),
                ]),
                .init(cells: [.init(content: [.inline([.text("Second row")])])]),
            ]
        )
    )
    let foot = XHTML.Table.Part.section(
        .init(
            .foot,
            rows: [
                .init(cells: [.init(content: [.inline([.text("Total")])], columnSpan: 2)])
            ]
        )
    )
    let table = XHTML.Table(
        parts: [
            .caption([.inline([.text("Reference table")])], attributes: ["class": "legend"]),
            .columnGroup([[:], [:]]),
            head,
        ] + (version == .epub2 ? [foot, body] : [body, foot]),
        attributes: ["id": "measurements"]
    )
    let blocks: [XHTML.Block] = [
        .text(.init(content: [.text("Before")])), .list(list), .list(description), .table(table),
        .text(.init(content: [.text("After")])),
    ]
    let chapter = EPUB.XHTMLContentDocument(id: "structures", title: "Structures", contentBlocks: blocks)
    let book = try EPUB(version: version, title: "Structured publication", language: "en", contentDocuments: [chapter])
    return (book, blocks)
}

private func makeBookWithImagePage(version: EPUB.Version) throws -> EPUB {
    let plate = EPUB.XHTMLContentDocument(
        id: "plate",
        title: "Plate",
        contentBlocks: [
            .image(
                .init(
                    source: "media/plate-one.png",
                    alternativeText: "An illustration & a caption",
                    attributes: ["id": "note-ref", "class": "plate"]
                )
            )
        ]
    )
    let note = Note(id: "detail", blocks: [.init(content: [.text("A short note.")])])
    let intro = EPUB.XHTMLContentDocument(
        id: "intro",
        title: "Introduction",
        contentBlocks: [
            .text(
                .init(content: [
                    .link(to: plate.href + "#note-ref", [.text("See plate")]), .text(" "), note.reference(),
                ])
            )
        ],
        includeTitleHeading: true
    )
    let end = EPUB.XHTMLContentDocument(id: "end", title: "Conclusion", blocks: [.init(content: [.text("The end.")])])
    return try EPUB(
        version: version,
        title: "Illustrated book",
        language: "en",
        contentDocuments: [intro, plate, end],
        assets: [
            .init(
                id: "image",
                mediaType: .png,
                source: .file(path: "media/plate-one.png", data: try coverPNG())
            )
        ]
    )
}

private func makeChapterBook(version: EPUB.Version) throws -> EPUB {
    let png = try coverPNG()
    let notes = EPUB.XHTMLContentDocument(
        id: "notes",
        title: "Notes",
        blocks: [
            TextBlock(content: [.text("Text of the note.")], attributes: ["id": "note-1"])
        ],
        isLinear: false
    )
    let image = RichText.element(.init(.image, attributes: ["src": "media/illustration.png", "alt": "Illustration"]))
    let chapter = EPUB.XHTMLContentDocument(
        id: "глава",
        title: "A chapter <one>",
        blocks: [
            TextBlock(content: [
                .text("Before "), .bold([.text("bold and "), .italic([.text("italic")])]), .text(" after "),
                image, .link(to: notes.href + "#note-1", [.text("[1]")]),
            ])
        ]
    )
    return try EPUB(
        version: version,
        title: "A book & its notes",
        language: "en",
        authors: ["Author"],
        contentDocuments: [chapter, notes],
        cover: .init(
            path: "media/cover.png",
            mediaType: .png,
            data: png,
            alternativeText: "A cover"
        ),
        assets: [
            .init(
                id: "illustration",
                mediaType: .png,
                source: .file(path: "media/illustration.png", data: png)
            ),
            .init(
                id: "css",
                mediaType: .css,
                source: .file(path: "styles/book.css", data: Data("p { line-height: 1.5; }".utf8))
            ),
        ],
        stylesheets: ["styles/book.css"],
        contentsTitle: "Table of contents",
        identifier: "urn:uuid:319154c3-e485-467d-919c-d8fd26a2580a"
    )
}

private func coverPNG() throws -> Data {
    try #require(
        Data(
            base64Encoded:
                "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+jRZkAAAAASUVORK5CYII="
        )
    )
}
