import EBOOK
import EPUB
import FB2
import Foundation
import Testing
import ZIPFoundation

@Test
func authoredEbookExportsFullXHTMLAndFB2Fallbacks() throws {
    let chapter = try EBOOK.Element.parse(
        Data(
            """
            <html xmlns="http://www.w3.org/1999/xhtml" xmlns:epub="http://www.idpf.org/2007/ops" xml:lang="en">
            <head><title>Chapter</title><link rel="stylesheet" href="../assets/style.css"/></head>
            <body>
              <h1 id="opening">Opening</h1>
              <p><strong>Bold <em>and italic</em></strong><u>underlined</u><br/>new line
                 <span style="font-weight: 700; text-decoration: line-through">styled</span>
                 <a epub:type="noteref" href="notes.xhtml#note">1</a>
              </p>
              <ol start="3"><li>First<ul><li>Nested</li></ul></li><li>Second</li></ol>
              <table><caption>Caption</caption><tbody><tr><th colspan="2">Wide</th></tr><tr><td>X</td><td>Y</td></tr></tbody></table>
              <p><img src="../assets/cover.png" alt="Cover"/></p>
              <p><ruby>漢<rt>kan</rt></ruby></p>
            </body>
            </html>
            """.utf8
        )
    )
    let notes = EBOOK.Document(
        id: "notes",
        title: "Notes",
        path: "text/notes.xhtml",
        language: "en",
        readingOrder: .nonLinear,
        content: [
            .element(
                .init(
                    "aside",
                    attributes: ["epub:type": "footnote", "id": "note"],
                    children: [
                        .element(.init("p", text: "A note."))
                    ]
                )
            )
        ]
    )
    let picture = try #require(
        Data(
            base64Encoded:
                "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+jX1sAAAAASUVORK5CYII="
        )
    )
    var book = EBOOK(
        metadata: .init(title: "Book", authors: ["Author"], language: "en", identifier: "book-id"),
        documents: [
            .init(id: "chapter", title: "Chapter", path: "text/chapter.xhtml", root: chapter),
            .init(id: "next", title: "Next chapter", content: [.element(.init("p", text: "More text."))]),
            notes,
        ],
        resources: [
            .init(id: "cover", mediaType: .png, source: .file(path: "assets/cover.png", data: picture)),
            .init(
                id: "style",
                mediaType: .css,
                source: .file(path: "assets/style.css", data: Data("u { color: red; }".utf8))
            ),
        ],
        coverResourceID: "cover"
    )
    book.metadata[.subject] = ["science", "Topic"]
    book.metadata[.publisher] = ["Publisher"]
    book.metadata[.rights] = ["Rights"]
    book.metadata.contributors.append(.init(name: "Translator", roles: [.translator], isCreator: false))
    book.metadata.series = [.init(name: "Series", position: "2")]

    let epub = try EBOOK(data: book.data(as: .epub), as: .epub)
    #expect(epub.documents[0].root == chapter)
    #expect(epub.metadata[.rights] == ["Rights"])
    #expect(epub.metadata.contributors.contains { $0.roles == [.translator] && $0.name == "Translator" })
    #expect(epub.coverResourceID == "cover")
    #expect(epub.navigation.map(\.title) == ["Chapter", "Next chapter"])

    let fb2 = try book.fb2()
    let markup = String(decoding: try fb2.data(), as: UTF8.self)
    #expect(
        markup.contains(
            "<strong>Bold <emphasis>and italic</emphasis></strong><style name=\"underline\">underlined</style>"
        )
    )
    #expect(markup.contains("<strong><strikethrough>styled"))
    #expect(markup.contains("3. First"))
    #expect(markup.contains("• Nested"))
    #expect(markup.contains("colspan=\"2\""))
    #expect(markup.contains("漢 (kan)"))
    #expect(fb2.textBodies.first?.sections.count == 2)
    #expect(fb2.textBodies.last?.name == "notes")
    let reference = try #require(
        fb2.textBodies.first?.sections.first?.paragraphs.flatMap(\.content).compactMap {
            if case let .element(link) = $0, link.linkRole == .noteReference { link } else { nil }
        }.first
    )
    #expect(try fb2.resolveNote(reference).note.blocks.map(\.plainText) == ["A note."])
    #expect(fb2.description?.publishInfo?.publisher?.value == "Publisher")
    #expect(fb2.coverImageReferences == ["#cover"])
    #expect(try fb2.resourceData(id: "cover") == picture)
    #expect(try EBOOK(data: book.data(as: .fb2(.zip)), as: .fb2()).metadata[.rights] == ["Rights"])
}

@Test
func importedFB2RegeneratesMetadataNotesAndPoetryFromTheModel() throws {
    let xml = """
        <FictionBook xmlns="http://www.gribuser.ru/xml/fictionbook/2.0" xmlns:link="http://www.w3.org/1999/xlink">
        <description>
          <title-info><genre>poetry</genre><author><first-name>Ada</first-name><last-name>Example</last-name></author>
          <book-title>Original</book-title><annotation><p>A <emphasis>poetic</emphasis> book.</p></annotation><lang>en</lang></title-info>
          <document-info><author><nickname>Producer</nickname></author><date>2025</date><id>verse-id</id><version>1.0</version></document-info>
          <custom-info info-type="imprint">Special</custom-info>
        </description>
        <body><section id="verse"><title><p>Poetry</p></title>
          <poem><stanza><v id="line1">One line</v><v><strikethrough>Two</strikethrough></v></stanza></poem>
          <p>Note <a type="note" link:href="#note1">1</a></p>
        </section></body>
        <body name="notes"><section id="note1"><p>The note.</p></section></body>
        </FictionBook>
        """
    var book = try EBOOK(data: Data(xml.utf8), as: .fb2())
    #expect(book.metadata.authors == ["Ada Example"])
    #expect(book.metadata[.description] == ["A poetic book."])
    book.metadata.title = "Edited"
    book = try book.editingElement(id: "line1", in: "verse") { $0.children = [.text("Edited line")] }
    #expect(book.documents.map(\.id) == ["verse", "note1"])
    #expect(book.documents.allSatisfy { $0.root.localName == "html" && $0.mediaType == .xhtml })

    let reconstructed = EBOOK(
        metadata: book.metadata,
        documents: book.documents,
        resources: book.resources,
        navigation: book.navigation,
        coverResourceID: book.coverResourceID
    )
    let fb2 = try book.fb2()
    #expect(try reconstructed.data(as: .fb2()) == fb2.data())
    #expect(fb2.title == "Edited")
    #expect(fb2.authors.first?.firstName == "Ada")
    #expect(fb2.description?.customInfo.first?.text.value == "Special")
    #expect(String(decoding: try fb2.data(), as: UTF8.self).contains("<v id=\"line1\">Edited line</v>"))

    let epub = try book.epub()
    #expect(epub.title == "Edited")
    #expect(epub.readingOrder.map(\.isLinear) == [true, false])
    let content = String(decoding: try epub.resourceData(id: book.documents[0].id), as: UTF8.self)
    #expect(content.contains("class=\"stanza\""))
    #expect(content.contains("Edited line"))
    #expect(content.contains("epub:type=\"noteref\" href=\"note1.xhtml#note1\""))
    #expect(epub.linkDiagnostics().isEmpty)
}

@Test(arguments: [EPUB.Version.epub2, .epub3])
func ebookRebuildsAnEPUBFromTheEditedModel(version: EPUB.Version) throws {
    let epub = try EPUB.Builder(title: "Original", language: "en", authors: ["Writer"], version: version)
        .addContentDocument(id: "first", title: "First", blocks: [.init(content: [.text("First text")])])
        .addContentDocument(id: "second", title: "Second", blocks: [.init(content: [.text("Second text")])])
        .addMetadata(.dublinCore(.publisher, "Publisher"))
        .addMetadata(.legacy("custom", "Keep"))
        .build()
    let unchanged = try EBOOK.Element.parse(epub.resourceData(id: "second"))

    var book = try EBOOK(epub: epub)
        .editingChapter(id: "first") {
            $0.content = [.element(.init("p", text: "Edited content"))]
            $0.title = "New label"
        }
        .addingChapter(id: "third", title: "Third", content: [.element(.init("p", text: "Third text"))])
    book.metadata.title = "Revised"
    book.metadata[.publisher] = ["Revised Publisher"]
    book.metadata.authors = ["New Writer"]
    book.documents.swapAt(0, 1)

    let edited = try EPUB(data: book.data(as: .epub), linkValidation: .onOpen)
    #expect(edited.version == .epub3)
    #expect(edited.resources.filter { $0.mediaType == EBOOK.MediaType.ncx.rawValue }.count == 1)
    let epub2 = try book.epub(version: .epub2)
    #expect(epub2.version == .epub2)
    #expect(epub2.resources.filter { $0.mediaType == EBOOK.MediaType.ncx.rawValue }.count == 1)
    #expect(edited.title == "Revised")
    #expect(edited.authors == ["New Writer"])
    #expect(edited.packageMetadata.values(for: .publisher).map(\.text) == ["Revised Publisher"])
    #expect(edited.packageMetadata.entries.contains { $0.kind == .legacy("custom") && $0.value == "Keep" })
    #expect(edited.readingOrder.map(\.resourceID) == ["second", "first", "third"])
    #expect(try edited.tableOfContents().map(\.title) == ["New label", "Second", "Third"])
    #expect(try edited.xhtml(resourceID: "first").blocks.map(\.plainText) == ["Edited content"])
    #expect(try EBOOK.Element.parse(edited.resourceData(id: "second")) == unchanged)
    #expect(epub.title == "Original")
}

@Test
func fb2FallbackKeepsLinksToTheFirstOccurrenceOfAnXHTMLAnchor() throws {
    let book = EBOOK(
        metadata: .init(title: "Duplicate anchor"),
        documents: [
            .init(
                id: "chapter",
                title: "Chapter",
                content: [
                    .element(.init("p", text: "First", attributes: ["id": "repeated"])),
                    .element(.init("p", text: "Second", attributes: ["id": "repeated"])),
                    .element(
                        .init("p", children: [.element(.init("a", text: "Go back", attributes: ["href": "#repeated"]))])
                    ),
                ]
            )
        ]
    )
    let fb2 = try book.fb2()
    let chapter = try #require(fb2.textSection(id: "chapter"))
    #expect(chapter.paragraphs.filter { $0.attributes["id"] == "repeated" }.map(\.plainText) == ["First"])
    #expect(fb2.linkDiagnostics.isEmpty)
}

@Test
func ebookDiscardsTheSourceContainerAndExportsAfterTheFileIsGone() throws {
    let original = try EPUB.Builder(title: "Book", language: "en")
        .addContentDocument(id: "chapter", title: "Chapter", blocks: [.init(content: [.text("Text")])])
        .build()
    let archive = try Archive(data: original.data(), accessMode: .update)
    let marker = Data("source container only".utf8)
    try archive.addEntry(with: "META-INF/source-marker", type: .file, uncompressedSize: Int64(marker.count)) {
        position,
        length in
        marker.subdata(in: Int(position)..<Int(position) + length)
    }

    let folder = try epubTestDirectory()
    defer { try? FileManager.default.removeItem(at: folder) }
    let url = folder.appendingPathComponent("original.epub")
    try #require(archive.data).write(to: url)
    let book = try EBOOK(contentsOf: url, as: .epub)
    try FileManager.default.removeItem(at: url)

    let output = try book.data(as: .epub)
    let rebuilt = try Archive(data: output, accessMode: .read)
    #expect(rebuilt["META-INF/source-marker"] == nil)
    #expect(try EPUB(data: output).xhtml(resourceID: "chapter").blocks.last?.plainText == "Text")
    #expect(try book.fb2().textSection(id: "chapter")?.paragraphs.last?.plainText == "Text")
}
