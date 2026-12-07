import EBOOKCore
import EPUB
import FB2
import Foundation
import Testing

@Test(arguments: [EPUB.Version.epub2, .epub3])
func buildsAndEditsEPUBContentDocumentsAndMetadata(version: EPUB.Version) throws {
    let original = try EPUB.Builder(title: "Original", language: "en", authors: ["Author"], version: version)
        .addContentDocument(id: "intro", title: "Introduction", blocks: [.init(content: [.text("Intro")])])
        .addContentDocument(id: "old", title: "Old chapter", blocks: [.init(content: [.text("Old text")])])
        .addContentDocument(id: "keep", title: "Keep", blocks: [.init(content: [.text("Keep exactly")])])
        .addMetadata(.dublinCore(.description, "Old description"))
        .addMetadata(.dublinCore(.subject, "Old subject"))
        .addAsset(.init(id: "css", mediaType: "text/css", source: .file(path: "style.css", data: Data("p {}".utf8))))
        .addStylesheet("style.css")
        .build()

    let originalDocument = try original.resourceData(id: "keep")
    let edited = try original.edit { draft in
        try draft.setTitle("Revised & updated")
            .setLanguage("fr")
            .setIdentifier("urn:example:revised")
            .addMetadata(.dublinCore(.publisher, "Publisher"))
        let description = try #require(draft.metadataEntries.firstIndex { $0.kind == .dublinCore(.description) })
        try draft.editMetadata(at: description) { _ in .dublinCore(.description, "New description") }
        let subject = try #require(draft.metadataEntries.firstIndex { $0.kind == .dublinCore(.subject) })
        try draft.removeMetadata(at: subject)
        try draft.removeContentDocument(id: "old")
            .insertContentDocument(.init(id: "new", title: "New", blocks: [.init(content: [.text("New text")])]), at: 1)
            .replaceContentDocument(
                with: .init(id: "intro", title: "Updated intro", blocks: [.init(content: [.text("Updated")])])
            )
    }

    let reopened = try EPUB(data: edited.data(), linkValidation: .onOpen)
    #expect(original.title == "Original")
    #expect(original.xhtmlReadingOrder.map(\.resourceID) == ["intro", "old", "keep"])
    #expect(reopened.title == "Revised & updated")
    #expect(reopened.languages == ["fr"])
    #expect(reopened.packageMetadata.values(for: .description).map(\.value) == ["New description"])
    #expect(reopened.packageMetadata.values(for: .subject).isEmpty)
    #expect(reopened.packageMetadata.values(for: .publisher).map(\.value) == ["Publisher"])
    #expect(reopened.xhtmlReadingOrder.map(\.resourceID) == ["intro", "new", "keep"])
    #expect(try reopened.tableOfContents().map(\.title) == ["Updated intro", "New", "Keep"])
    let legacyNavigation = try #require(reopened.resources.first { $0.mediaType == MediaType.ncx })
    let ncx = try PublicationXML(data: reopened.resourceData(id: legacyNavigation.id)).root
    let namespace = XMLNamespace.ncx
    let uid = ncx.first("head", in: namespace)?.all("meta", in: namespace)
        .first { $0.attributes["name"] == "dtb:uid" }?.attributes["content"]
    let labels = ncx.first("navMap", in: namespace)?.all("navPoint", in: namespace).compactMap {
        $0.first("navLabel", in: namespace)?.first("text", in: namespace)?.text
    }
    #expect(uid == "urn:example:revised")
    #expect(labels == ["Updated intro", "New", "Keep"])
    #expect(try reopened.xhtml(resourceID: "new").blocks.last?.content == [.text("New text")])
    #expect(try reopened.resourceData(id: "keep") == originalDocument)
    #expect(try reopened.resourceData(id: "css") == Data("p {}".utf8))

    #if os(macOS) || os(Linux)
        if let validator = ProcessInfo.processInfo.environment["SWIFT_EBOOK_EPUBCHECK"] {
            let folder = try epubTestDirectory()
            defer { try? FileManager.default.removeItem(at: folder) }
            let url = folder.appendingPathComponent("edited.epub")
            try reopened.write(to: url)
            let process = Process()
            process.executableURL = URL(fileURLWithPath: validator)
            process.arguments = [url.path]
            try process.run()
            process.waitUntilExit()
            #expect(process.terminationStatus == 0)
        }
    #endif
}

@Test func rejectsEPUBContentDocumentRemovalWithLiveLinksAndCanRepairInSameEdit() throws {
    let target = EPUB.XHTMLContentDocument(
        id: "target",
        title: "Target",
        blocks: [.init(content: [.text("Target")])]
    )
    let book = try EPUB.Builder(title: "Book", language: "en")
        .addContentDocument(
            id: "first",
            title: "First",
            blocks: [
                .init(content: [.link(to: target.href, [.text("Go to target")])])
            ]
        )
        .addContentDocument(target)
        .build()

    #expect(throws: EPUB.Failure.self) {
        try book.edit { try $0.removeContentDocument(id: "target") }
    }
    #expect(book.xhtmlReadingOrder.count == 2)

    let repaired = try book.edit {
        try $0.removeContentDocument(id: "target")
            .replaceContentDocument(
                with: .init(id: "first", title: "First", blocks: [.init(content: [.text("Repaired")])])
            )
    }
    #expect(repaired.xhtmlReadingOrder.map(\.resourceID) == ["first"])
    #expect(repaired.linkDiagnostics().isEmpty)
}

@Test func buildsAndEditsFB2SectionsAndMetadata() throws {
    let original = try FB2.Builder(
        title: "Original",
        language: "en",
        authors: [.init(firstName: "A", lastName: "Writer")]
    )
    .editMetadata {
        $0.titleInfo?.keywords = .init("Remove me")
        $0.customInfo.append(.init(type: "private", text: .init("Keep me")))
    }
    .addSection(id: "old", title: "Old chapter", blocks: [.paragraph("Old")])
    .addSection(
        .init(
            title: "Nested",
            content: .sections([
                .init(id: "keep", title: "Keep", content: .blocks([.paragraph("Keep this text")]))
            ])
        )
    )
    .addStylesheet(.css("p {}"))
    .build()

    let edited = try original.edit {
        try $0.editMetadata {
            $0.titleInfo?.title?.value = "Revised & updated"
            $0.titleInfo?.keywords = nil
            $0.titleInfo?.translators.append(.init(nickname: "Translator"))
            $0.customInfo.append(.init(type: "new", text: .init("Added")))
        }
        .replaceSection(
            at: .init(bodyIndex: 0, sectionIndices: [0]),
            with: .init(id: "old", title: "Updated", blocks: [.paragraph("Updated")])
        )
        .insertSection(.init(id: "new", title: "New", blocks: [.paragraph("New")]), at: 1)
        .removeSection(at: .init(bodyIndex: 0, sectionIndices: [0]))
        .renameSection(at: .init(bodyIndex: 0, sectionIndices: [1, 0]), to: "Renamed nested chapter")
    }

    let reopened = try FB2(data: edited.data(container: .zip))
    #expect(original.title == "Original")
    #expect(original.mainSections.first?.id == "old")
    #expect(reopened.title == "Revised & updated")
    #expect(reopened.description?.titleInfo?.keywords == nil)
    #expect(reopened.translators.map(\.nickname) == ["Translator"])
    #expect(reopened.description?.customInfo.map(\.text.value) == ["Keep me", "Added"])
    #expect(reopened.mainSections.first?.id == "new")
    #expect(reopened.textSection(id: "keep")?.title.first?.content == [.text("Renamed nested chapter")])
    #expect(reopened.textSection(id: "keep")?.paragraphs.first?.content == [.text("Keep this text")])
    #expect(reopened.stylesheets == original.stylesheets)

    #if os(macOS) || os(Linux)
        if let schema = ProcessInfo.processInfo.environment["SWIFT_EBOOK_FB2_SCHEMA"] {
            let folder = try epubTestDirectory()
            defer { try? FileManager.default.removeItem(at: folder) }
            let url = folder.appendingPathComponent("edited.fb2")
            try reopened.write(to: url)
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/xmllint")
            process.arguments = ["--noout", "--schema", schema, url.path]
            try process.run()
            process.waitUntilExit()
            #expect(process.terminationStatus == 0)
        }
    #endif
}

@Test func editsSpineAndNestedNavigationForAnExistingEPUB() throws {
    let container = """
        <container xmlns="urn:oasis:names:tc:opendocument:xmlns:container" version="1.0">
        <rootfiles><rootfile full-path="OPS/book.opf" media-type="application/oebps-package+xml"/></rootfiles>
        </container>
        """
    let package = """
        <package xmlns="http://www.idpf.org/2007/opf" version="3.0" unique-identifier="uid">
          <metadata xmlns:dc="http://purl.org/dc/elements/1.1/">
            <dc:title>Book</dc:title><dc:language>en</dc:language><dc:identifier id="uid">urn:example:original</dc:identifier>
            <meta property="dcterms:modified">2025-01-01T00:00:00Z</meta>
          </metadata>
          <manifest>
            <item id="nav" href="nav/contents.xhtml" media-type="application/xhtml+xml" properties="nav"/>
            <item id="old" href="text/chapter-01.xhtml" media-type="application/xhtml+xml"/>
            <item id="keep" href="text/chapter-02.xhtml" media-type="application/xhtml+xml"/>
          </manifest>
          <spine><itemref idref="old"/><itemref idref="keep"/></spine>
        </package>
        """
    let navigation = """
        <html xmlns="http://www.w3.org/1999/xhtml" xmlns:epub="http://www.idpf.org/2007/ops">
          <head><title>Contents</title></head><body><nav epub:type="toc"><ol>
            <li><a href="../text/chapter-01.xhtml">Remove</a><ol>
              <li><a href="../text/chapter-02.xhtml#anchor">Fragment label</a></li>
            </ol></li>
          </ol></nav></body>
        </html>
        """
    let content = """
        <html xmlns="http://www.w3.org/1999/xhtml">
        <head><title>Document title</title></head><body><p id="anchor">Text</p></body>
        </html>
        """
    let original = try EPUB(
        data: makeEPUBArchive([
            ("mimetype", Data("application/epub+zip".utf8)),
            ("META-INF/container.xml", Data(container.utf8)), ("OPS/book.opf", Data(package.utf8)),
            ("OPS/nav/contents.xhtml", Data(navigation.utf8)), ("OPS/text/chapter-01.xhtml", Data(content.utf8)),
            ("OPS/text/chapter-02.xhtml", Data(content.utf8)),
        ])
    )
    let edited = try original.edit {
        try $0.removeContentDocument(id: "old")
            .insertContentDocument(
                .init(
                    id: "added",
                    title: "Added title",
                    blocks: [.init(content: [.text("New")])],
                    navigationLabel: "Added label"
                )
            )
            .moveSpineItem(from: 1, to: 0)
    }

    #expect(edited.readingOrder.map(\.resourceID) == ["added", "keep"])
    let toc = try edited.tableOfContents()
    #expect(toc.map(\.title) == ["Fragment label", "Added label"])
    #expect(toc.map(\.href) == ["../text/chapter-02.xhtml#anchor", "../text-added.xhtml"])
    #expect(try edited.xhtml(resourceID: "added").title == "Added title")
    #expect(try edited.resourceData(id: "keep") == Data(content.utf8))
}

@Test func rejectsRemovingTheLastFB2MainSection() throws {
    let book = try FB2.Builder(title: "Book", language: "en", authors: [.init(nickname: "Author")])
        .addSection(id: "main", blocks: [.paragraph("Text")])
        .build()
    let location = try #require(book.mainSections.first?.location)

    #expect(throws: FB2.CreationError.missingField("sections")) {
        try book.edit { try $0.removeSection(at: location) }
    }
    #expect(book.mainSections.map(\.id) == ["main"])

    let revised = try book.edit {
        try $0.removeSection(at: location)
            .insertSection(.init(id: "replacement", blocks: [.paragraph("Replacement")]))
    }
    #expect(revised.mainSections.map(\.id) == ["replacement"])
}
