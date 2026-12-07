import EBOOKCore
import EPUB
import FB2
import Foundation
import Testing

private let sharedMarkup: [RichText] = [
    .text("Before "),
    .bold([.text("bold and "), .italic([.text("italic")])]),
    .text(" H"),
    .element(.init(.subscriptText, children: [.text("2")])),
    .text("O & "),
    .element(.init(.superscript, children: [.text("2")])),
    .text(" after."),
]

@Test func readsXHTMLInlineElementsAndExplicitCSSInOrder() throws {
    let input = """
        <html xmlns="http://www.w3.org/1999/xhtml" xml:lang="en">
        <head><title>Markup</title><link rel="stylesheet" href="styles/main.css"/></head>
        <body><section><h2>Title</h2><p id="mixed">Before <b>bold <i>italic</i></b> and <span class="notice" style="font-weight: 700; font-style: italic; text-decoration: underline">styled</span><br/>after.</p></section></body>
        </html>
        """
    let document = try EPUB.XHTMLDocument(data: Data(input.utf8))
    #expect(document.data == Data(input.utf8))
    #expect(document.stylesheets == ["styles/main.css"])
    #expect(document.blocks.map(\.kind) == [.heading(level: 2), .paragraph])
    let block = try #require(document.blocks.last)
    #expect(block.attributes["id"] == "mixed")
    #expect(block.plainText == "Before bold italic and styled\nafter.")
    #expect(block.content[1] == .bold([.text("bold "), .italic([.text("italic")])]))
    guard case let .element(styled) = block.content[3] else {
        Issue.record("Expected the styled span in document order")
        return
    }
    #expect(styled.kind == .span)
    #expect(styled.attributes["class"] == "notice")
    #expect(styled.declaredFormatting == [.bold, .italic, .underline])
}

@Test(arguments: [EPUB.Version.epub2, .epub3])
func createsAFormattedChapterAndReadsItFromEPUB(version: EPUB.Version) throws {
    let book = try makeRichEPUB(version: version)
    let reopened = try EPUB(data: book.data())
    let chapter = try reopened.xhtml(resourceID: "chapter")
    #expect(reopened.version == version)
    #expect(chapter.title == "Chapter")
    #expect(chapter.stylesheets == ["chapter.css"])
    let paragraph = try #require(chapter.blocks.last)
    #expect(Array(paragraph.content.prefix(sharedMarkup.count - 1)) == Array(sharedMarkup.dropLast()))
    #expect(paragraph.plainText == "Before bold and italic H2O & 2 after. Underlined. Crossed out.")
    let underline = try #require(paragraph.content.dropFirst(sharedMarkup.count).first)
    guard case let .element(underlined) = underline,
        case let .element(crossedOut)? = paragraph.content.dropLast().last
    else {
        Issue.record("Expected decoration in chapter order")
        return
    }
    #expect(underlined.declaredFormatting == [.underline])
    #expect(crossedOut.declaredFormatting == [.strikethrough])
    #expect(String(decoding: chapter.data, as: UTF8.self).contains("H<sub>2</sub>O &amp; <sup>2</sup>"))
}

@Test func createsAndReadsFB2FormattingAndNoteTargets() throws {
    let created = try makeRichFB2()
    let output = try created.data()
    let reopened = try FB2(data: output)
    let chapter = try #require(reopened.textSection(id: "chapter"))
    let paragraph = try #require(chapter.paragraphs.first)
    #expect(chapter.title.first?.plainText == "Chapter")
    #expect(paragraph.attributes["id"] == "paragraph")
    #expect(Array(paragraph.content.prefix(sharedMarkup.count)) == sharedMarkup)
    #expect(
        paragraph.content.last
            == .element(
                .init(
                    .link,
                    children: [.text("[1]")],
                    attributes: ["href": "#note1", "type": "note"],
                    linkRole: .noteReference
                )
            )
    )
    #expect(reopened.textBodies.last?.name == "notes")
    #expect(reopened.textSection(id: "note1")?.paragraphs.first?.plainText == "Note text.")
    let xml = String(decoding: output, as: UTF8.self)
    #expect(xml.contains("<strong>bold and <emphasis>italic</emphasis></strong>"))
    #expect(xml.contains("xlink:href=\"#note1\""))
}

@Test func rejectsUnsupportedFB2MarkupAndInvalidXHTMLAttributeNames() {
    #expect(throws: FB2.CreationError.unsupportedInlineMarkup(.underline)) {
        try FB2(
            title: "Book",
            language: "en",
            authors: [.init(nickname: "Author")],
            sections: [
                .init(content: .blocks([.richParagraph([.element(.init(.underline, children: [.text("Text")]))])]))
            ]
        )
    }

    #expect(throws: RichTextError.invalidAttributeName("class class")) {
        try EPUB.XHTMLDocument(
            title: "Chapter",
            language: "en",
            blocks: [.init(content: [.text("Text")], attributes: ["class class": "x"])]
        )
    }
}

#if os(macOS) || os(Linux)
    @Test(
        .enabled(if: ProcessInfo.processInfo.environment["SWIFT_EBOOK_EPUBCHECK"] != nil),
        arguments: [EPUB.Version.epub2, .epub3]
    )
    func formattedEPUBPassesEPUBCheck(version: EPUB.Version) throws {
        let validator = try #require(ProcessInfo.processInfo.environment["SWIFT_EBOOK_EPUBCHECK"])
        let folder = try epubTestDirectory()
        defer { try? FileManager.default.removeItem(at: folder) }
        let output = folder.appendingPathComponent("formatted.epub")
        try makeRichEPUB(version: version).write(to: output)
        try validate(at: validator, arguments: [output.path])
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["SWIFT_EBOOK_FB2_SCHEMA"] != nil))
    func formattedFB2PassesXSDValidation() throws {
        let schema = try #require(ProcessInfo.processInfo.environment["SWIFT_EBOOK_FB2_SCHEMA"])
        let folder = try epubTestDirectory()
        defer { try? FileManager.default.removeItem(at: folder) }
        let output = folder.appendingPathComponent("formatted.fb2")
        try makeRichFB2().write(to: output)
        try validate(at: "/usr/bin/env", arguments: ["xmllint", "--nonet", "--noout", "--schema", schema, output.path])
    }

    private func validate(at path: String, arguments: [String]) throws {
        let validator = Process()
        validator.executableURL = URL(fileURLWithPath: path)
        validator.arguments = arguments
        try validator.run()
        validator.waitUntilExit()
        #expect(validator.terminationStatus == 0)
    }
#endif

private func makeRichFB2() throws -> FB2 {
    let reference = RichText.element(
        .init(.link, children: [.text("[1]")], attributes: ["href": "#note1", "type": "note"])
    )
    return try FB2(
        title: "Rich text",
        language: "en",
        authors: [.init(nickname: "Author")],
        sections: [
            .init(
                id: "chapter",
                title: "Chapter",
                content: .blocks([
                    .richParagraph(sharedMarkup + [reference], attributes: ["id": "paragraph"])
                ])
            )
        ],
        notes: [.init(id: "note1", content: .blocks([.paragraph("Note text.")]))]
    )
}

private func makeRichEPUB(version: EPUB.Version) throws -> EPUB {
    let chapter = try EPUB.XHTMLDocument(
        title: "Chapter",
        language: "en",
        blocks: [
            .init(.heading(level: 1), content: [.text("Chapter")], attributes: ["id": "start"]),
            .init(
                content: sharedMarkup + [
                    .text(" "),
                    .element(.init(.underline, children: [.text("Underlined")])),
                    .text(". "),
                    .element(.init(.strikethrough, children: [.text("Crossed out")])),
                    .text("."),
                ]
            ),
        ],
        stylesheets: ["chapter.css"],
        version: version
    )
    let uid = "urn:uuid:264574ab-2539-4cad-8519-6299c7ef394d"
    let nav: EPUB.Asset
    switch version {
    case .epub2:
        let ncx = """
            <ncx xmlns="http://www.daisy.org/z3986/2005/ncx/" version="2005-1" xml:lang="en">
            <head><meta name="dtb:uid" content="\(uid)"/></head><docTitle><text>Rich text</text></docTitle>
            <navMap><navPoint id="chapter"><navLabel><text>Chapter</text></navLabel>
            <content src="chapter.xhtml#start"/></navPoint></navMap></ncx>
            """
        nav = .init(id: "nav", mediaType: .ncx, source: .file(path: "toc.ncx", data: Data(ncx.utf8)))
    case .epub3:
        let xhtml = """
            <html xmlns="http://www.w3.org/1999/xhtml" xmlns:epub="http://www.idpf.org/2007/ops" xml:lang="en">
            <head><title>Contents</title></head><body>
            <nav epub:type="toc"><ol><li><a href="chapter.xhtml#start">Chapter</a></li></ol></nav>
            </body></html>
            """
        nav = .init(id: "nav", path: "nav.xhtml", xhtml: try .init(data: Data(xhtml.utf8)))
    }
    return try EPUB(
        version: version,
        title: "Rich text",
        language: "en",
        identifier: uid,
        assets: [
            .init(id: "chapter", path: "chapter.xhtml", xhtml: chapter),
            nav,
            .init(
                id: "css",
                mediaType: .css,
                source: .file(path: "chapter.css", data: Data("body { color: black; }".utf8))
            ),
        ],
        readingOrder: [.init(resourceID: "chapter")],
        navigationID: "nav"
    )
}
