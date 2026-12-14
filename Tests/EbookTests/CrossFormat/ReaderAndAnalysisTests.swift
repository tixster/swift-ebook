import EBOOK
import EBOOKCore
import EPUB
import FB2
import Foundation
import Testing

private func atlas(bytes: Data = Data([1, 2, 3])) throws -> EBOOK {
    try EBOOK.Builder(title: "Atlas", authors: ["Ada"], language: .english)
        .addChapter(
            id: "first",
            title: "First",
            path: "text/first.xhtml",
            content: [.element(.init("p", text: "Hello"))]
        )
        .addIllustration(
            id: "map",
            data: bytes,
            mediaType: .png,
            path: "a/map.png",
            to: "first",
            alternativeText: "Map"
        )
        .addChapter(id: "second", title: "Second", content: [.element(.init("p", text: "Bye"))])
        .addIllustration(id: "next", data: Data([4, 5, 6]), mediaType: .png, path: "a/next.png", to: "second")
        .setCover(resourceID: "map")
        .build()
}

@Test(arguments: [EBOOK.Format.epub, .fb2(.xml), .fb2(.zip)])
func readsChaptersOnDemandAndBoundsByteCache(_ format: EBOOK.Format) async throws {
    let data = try atlas().data(as: format)
    let reader = try EBOOK.Reader(data: data, options: .init(cacheBytes: 4))
    #expect(reader.format == format)
    #expect(reader.metadata.title == "Atlas")
    #expect(reader.chapters.count == 2)
    var texts: [String] = []
    for try await chapter in reader.chapters { texts.append(chapter.plainText()) }
    #expect(texts.first?.contains("Hello") == true)
    #expect(texts.last?.contains("Bye") == true)
    #expect(throws: EBOOK.Failure.unknownDocument("-1")) { try reader.chapters.chapter(at: -1) }
    #expect(reader.cachedBytes == 0)
    let items = try reader.resources(matching: .images)
    let first = try #require(items.first { $0.id == "map" })
    let next = try #require(items.first { $0.id == "next" })
    #expect(try first.data() == Data([1, 2, 3]))
    #expect(try first.data() == Data([1, 2, 3]))
    #expect(reader.cacheHits == 1)
    _ = try next.data()
    _ = try first.data()
    #expect(reader.cachedBytes == 3)
    #expect(reader.cacheHits == 1)
    reader.clearCache()
    #expect(reader.cachedBytes == 0)
    #expect(throws: ReadingLimits.Failure.resourceSize) {
        try EBOOK.Reader(data: data, options: .init(limits: .init(maximumResourceBytes: 8)))
    }
    #expect(throws: ReadingLimits.Failure.totalSize) {
        try EBOOK.Reader(data: data, options: .init(limits: .init(maximumTotalBytes: 1)))
    }
    if format != .fb2(.xml) {
        #expect(throws: ReadingLimits.Failure.entryCount) {
            try EBOOK.Reader(data: data, options: .init(limits: .init(maximumEntries: 0)))
        }
    }
}

@Test(arguments: [EBOOK.Format.epub, .fb2(.zip)])
func streamsLargePayloadAndProtectsExistingFile(_ format: EBOOK.Format) throws {
    let payload = Data(repeating: 62, count: 196609)
    let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let output = url.appendingPathExtension("png")
    defer {
        try? FileManager.default.removeItem(at: url)
        try? FileManager.default.removeItem(at: output)
    }
    try atlas(bytes: payload).write(to: url, as: format)
    let reader = try EBOOK.Reader(contentsOf: url, options: .init(cacheBytes: payload.count))
    let cover = try #require(reader.resources(matching: .cover).first)
    try cover.write(to: output)
    #expect(try Data(contentsOf: output) == payload)
    #expect(reader.cachedBytes == 0)
    #expect(throws: (any Error).self) { try cover.write(to: output) }
    #expect(try Data(contentsOf: output) == payload)
}

@Test
func inspectsImageHeadersIncludingTruncatedAndSlicedInputs() throws {
    let png = Data([0, 137, 80, 78, 71, 13, 10, 26, 10, 0, 0, 0, 13, 73, 72, 68, 82, 0, 0, 0, 16, 0, 0, 1, 0])
        .dropFirst()
    #expect(PublicationMediaType.detect(from: png) == .png)
    #expect(PublicationMediaType(fileExtension: ".JpG") == .jpeg)
    #expect(PublicationMediaType(fileExtension: "weird") == nil)
    #expect(PublicationMediaType.svg.isVector)
    #expect(PublicationMediaType.png.isRaster)
    #expect(ImageInfo(data: png)?.height == 256)
    #expect(ImageInfo(data: png)?.width == 16)
    let jpeg = Data([255, 216, 255, 192, 0, 8, 8, 0, 17, 0, 23, 1])
    #expect(ImageInfo(data: jpeg)?.height == 17)
    #expect(ImageInfo(data: jpeg)?.width == 23)
    let webp = Data("RIFF0000WEBPVP8X0000".utf8) + Data([2, 0, 0, 0, 1, 0, 0, 2, 0, 0])
    #expect(ImageInfo(data: webp)?.isAnimated == true)
    #expect(ImageInfo(data: webp)?.height == 3)
    let gif = Data("GIF89a".utf8) + Data([1, 0, 2, 0, 0, 0, 0, 59])
    #expect(ImageInfo(data: gif)?.isAnimated == false)
    for data in [png, jpeg, webp, gif] {
        for end in 0..<data.count { _ = ImageInfo(data: data.prefix(end)) }
    }
}

@Test
func followsStylesheetsCandidatesAndDataURLsAndRedirectsAssets() throws {
    var book = try atlas()
    book.documents[0].root = try EBOOK.Element.parse(
        Data(
            """
            <html xmlns="http://www.w3.org/1999/xhtml">
            <head><title>First</title><link rel="stylesheet" href="../styles/main.css"/></head>
            <body><picture><source srcset="../a/map.png 1x, ../a/next.png 2x"/>
            <img src="data:image/png;base64,QQ==" style="background:url('../a/map.png#fragment')"/></picture>
            <img src="data:image/png,%FF%00"/></body></html>
            """.utf8
        )
    )
    book.resources.append(
        .init(
            id: "css",
            mediaType: .css,
            source: .file(
                path: "styles/main.css",
                data: Data("/*url(../a/copy.png)*/ @import 'main.css'; p { background: url(../a/next.png) }".utf8)
            )
        )
    )
    book.resources.append(.init(id: "copy", mediaType: .png, source: .file(path: "a/copy.png", data: Data([1, 2, 3]))))
    let selected = try book.resources(matching: .illustrations, in: "first")
    #expect(try selected.map { try $0.data() } == [Data([4, 5, 6]), Data([1, 2, 3]), Data([65]), Data([255, 0])])
    #expect(try book.usages(of: "map").count == 3)
    #expect(try book.usages(of: "next").contains { $0.source == .stylesheet("css") })
    #expect(book.unusedResources().map(\.id) == ["copy"])
    #expect(book.duplicateResources().first?.map(\.id) == ["map", "copy"])
    #expect(throws: EBOOK.Failure.resourceInUse("map")) { try book.removingResource(id: "map") }
    let revised = try book.removingResource(id: "map", redirectingTo: "copy")
    #expect(revised.coverResourceID == "copy")
    #expect(try revised.usages(of: "copy").count == 3)
    #expect(try revised.usages(of: "copy").contains { $0.reference == "../a/copy.png#fragment" })
    #expect(try book.removingResource(id: "copy").resources.count == 3)
    #expect(try book.replacingResource(id: "copy", with: Data([9])).duplicateResources().isEmpty)
    let moved = try book.movingChapter(id: "first", to: "a/b/first.xhtml")
    #expect(try moved.resources(matching: .illustrations, in: "first").map(\.id) == selected.map(\.id))
}

@Test
func nativeChapterResourcesAndXPath() throws {
    let book = try atlas()
    let epub = try book.epub()
    let fb2 = try book.fb2()
    #expect(try epub.resources(matching: .images, in: "first").map(\.id) == ["map"])
    #expect(try fb2.resources(matching: .images, in: "first").map(\.id) == ["map"])
    #expect(try epub.xpath("//dc:title/text()").first?.value == "Atlas")
    #expect(try epub.xpath("//xhtml:img/@src", in: "first").first?.value == "../a/map.png")
    #expect(try book.xpath("//xhtml:img[@alt='Map']/@src", in: "first").first?.value == "../a/map.png")
    #expect(try fb2.xpath("/fb:FictionBook/fb:body/fb:section[1]//fb:image/@xlink:href").map(\.value) == ["#map"])
    #expect(try fb2.xpath("//fb:section[last()]/@id").first?.value == "second")
    #expect(try fb2.xpath("//*[@id='first']//fb:p/text()").map(\.value).contains("Hello"))
    #expect(
        try fb2.xpath("//b:book-title", namespaces: ["b": "http://www.gribuser.ru/xml/fictionbook/2.0"]).first?.value
            == "Atlas"
    )
}

@Test
func xpathPreservesMixedTextAndRejectsUnsupportedSyntax() throws {
    let root = try EBOOK.Element.parse(Data("<r><p id='a'>A<b>B</b>C</p><p id='ab'>D</p></r>".utf8))
    let query = try PublicationXPath("//p[contains(@id,'a')]//text()")
    #expect(try root.xpath(query).map(\.value) == ["A", "B", "C", "D"])
    #expect(try root.xpath("//p[1]/text()").map(\.value) == ["A", "C"])
    #expect(try root.xpath("//*[local-name()='b']").first?.value == "B")
    #expect(try root.xpath("//p[@id]").map(\.value) == ["ABC", "D"])
    #expect(try root.xpath("//absent").isEmpty)
    #expect(throws: PublicationXPath.Failure.unsupportedExpression("//z:xyz")) { try root.xpath("//z:xyz") }
    #expect(try root.xpath("//p | //b").map(\.value) == ["ABC", "B", "D"])
    #expect(try root.xpath("//b/ancestor::p[@id='a' and string-length(.)=3]/@id").first?.value == "a")
    #expect(try root.xpath("//p/@id/b").isEmpty)
    #expect(try root.xpath("/").first?.kind == .document)
    #expect(throws: PublicationXPath.Failure.expectedNodeSet) { try root.xpath("count(//p)") }
    for expression in ["", "//", "//p[]", "//p["] {
        #expect(throws: PublicationXPath.Failure.self) { try root.xpath(expression) }
    }
}

@Test
func extractsNativeChapterCandidatesThroughReader() throws {
    let source = try atlas()
    for format in [EBOOK.Format.epub, .fb2(.zip)] {
        let reader = try EBOOK.Reader(data: source.data(as: format), options: .init(cacheBytes: 16))
        let items = try reader.resources(matching: .images, in: "first")
        #expect(items.map(\.id) == ["map"])
        #expect(try items.first?.data() == Data([1, 2, 3]))
    }
}

@Test
func htmlResourcesUseHTMLParsingAndXHTMLRemainsStrict() throws {
    let data = Data("<!doctype html><title>Книга</title><p>До<br>после&nbsp;<img src='a.jpg'>".utf8)
    let query = try PublicationXPath("//p/img/@src")
    guard case .nodes(let matches) = try query.evaluate(data: data, html: true) else {
        Issue.record("Expected an HTML attribute")
        return
    }
    #expect(matches.first?.value == "a.jpg")
    #expect(throws: PublicationXML.ParseError.self) { try query.evaluate(data: data) }
    let xml = try PublicationXML(data: data, html: true)
    let document = try EPUB.XHTMLDocument(data: xml.serialized())
    #expect(document.title == "Книга")
    #expect(document.body.localName == "body")
}

@Test
func nativeXPathUsesNamespacesAndPreservesNonElementNodes() throws {
    let xml = #"<r xmlns="urn:book"><?edit keep?><!--note--><p>Text</p><p xmlns="">Plain</p></r>"#
    let root = try EBOOK.Element.parse(Data(xml.utf8))
    #expect(try root.xpath("//p").map(\.value) == ["Plain"])
    #expect(try root.xpath("//b:p", namespaces: ["b": "urn:book"]).map(\.value) == ["Text"])
    #expect(try root.xpath("//processing-instruction() | //comment()").map(\.value) == ["keep", "note"])
}

@Test
func scopedXMLStopsAfterMetadataEvenWithADoctype() throws {
    let source = """
        <!DOCTYPE FictionBook SYSTEM "https://example.invalid/book.dtd">
        <FictionBook xmlns="http://www.gribuser.ru/xml/fictionbook/2.0">
        <description>Book</description><body><broken>
        """
    let data = Data(source.utf8)
    let xml = try PublicationXML(
        data: data,
        scope: .throughChild(name: "description", namespace: XMLNamespace.fictionBook)
    )
    #expect(xml.root.text.trimmingCharacters(in: .whitespacesAndNewlines) == "Book")
    #expect(throws: PublicationXML.ParseError.self) { _ = try PublicationXML(data: data) }
    #expect(PublicationMediaType.detect(from: Data("<!DOCTYPE html><html><body>".utf8)) == .html)
}

@Test
func compiledQueriesBorrowLiveDocumentsAcrossCopyOnWrite() throws {
    let source = try atlas()
    let epub = try source.epub()
    let fb2 = try source.fb2()
    var editedEPUB = epub
    var editedFB2 = fb2
    let titles = try PublicationXPath("//dc:title | //fb:title-info/fb:book-title")
    let images = try PublicationXPath("//xhtml:img/@src")
    let snapshot = try editedFB2.xpath(titles)

    try editedEPUB.replaceTitle(with: "EPUB update")
    try editedFB2.replaceTitle(with: "FB2 update")
    #expect(try editedEPUB.xpath(titles).first?.value == "EPUB update")
    #expect(try editedFB2.xpath(titles).first?.value == "FB2 update")
    #expect(try epub.xpath(titles).first?.value == "Atlas")
    #expect(try fb2.xpath(titles) == snapshot)
    #expect(snapshot.first?.value == "Atlas")
    let resources = try editedEPUB.xpath(images, in: "first")
    #expect(try source.xpath(images, in: "first") == resources)
}

@Test
func retainedEditorCannotChangePublishedFB2() throws {
    let book = try atlas().fb2()
    var retained: FB2.Editor?
    let result = try book.edit { editor in
        retained = editor
        try editor.setTitle("Edited")
    }
    try retained?.setTitle("Later")
    #expect(result.title == "Edited")
    #expect(book.title == "Atlas")
}

@Test
func nativeClonePreservesInstructionsAndMixedContent() throws {
    let data = Data("<?before book?><r><t><!--start-->Old<?keep info?>text</t></r><!--end-->".utf8)
    let original = try PublicationXML(data: data)
    let copy = try original.cloned()
    let title = try #require(copy.root.elements.first)
    #expect(title.replaceText(with: "A & B"))
    let query = try PublicationXPath("//processing-instruction() | //comment() | //text()")
    guard case .nodes(let changed) = try copy.evaluateXPath(query, variables: [:]),
        case .nodes(let unchanged) = try original.evaluateXPath(query, variables: [:])
    else {
        Issue.record("Expected XML nodes")
        return
    }
    #expect(changed.map(\.value) == ["book", "start", "A & B", "info", "end"])
    #expect(unchanged.map(\.value) == ["book", "start", "Old", "info", "text", "end"])
}

@Test
func xpathScalarsAndVariablesAcrossPublicationFormats() throws {
    let source = try atlas()
    let epub = try source.epub()
    let fb2 = try source.fb2()
    #expect(try fb2.xpathNumber("count(//fb:body/fb:section)") == 2)
    #expect(try fb2.xpathString("normalize-space(//fb:book-title)") == "Atlas")
    #expect(try fb2.xpathBool("boolean(//fb:body[@name='missing'])") == false)
    #expect(try epub.xpathString("string(//dc:title)") == "Atlas")
    #expect(try epub.xpathBool("count(//opf:item) >= $min and $enabled", variables: ["min": 2, "enabled": true]))
    let query = try PublicationXPath("count(//xhtml:img[@alt=$label])")
    #expect(try epub.xpathNumber(query, in: "first", variables: ["label": "Map"]) == 1)
    #expect(try source.xpathNumber(query, in: "first", variables: ["label": "Other"]) == 0)
    #expect(try source.xpathString("string(//xhtml:img/@alt)", in: "first") == "Map")
    #expect(try epub.xpathBool("boolean(//xhtml:img)", in: "first"))
    #expect(try fb2.xpath("//fb:section[@id=$id]/@id", variables: ["id": "first"]).first?.value == "first")
    #expect(throws: PublicationXPath.Failure.expectedString) { try fb2.xpathString("count(//fb:p)") }
    #expect(throws: PublicationXPath.Failure.expectedNumber) { try epub.xpathNumber("false()") }
    #expect(throws: PublicationXPath.Failure.expectedBool) { try source.xpathBool("//xhtml:img", in: "first") }
}

@Test
func relativeXPathKeepsAncestorsAndRebindsVariables() throws {
    let source = try atlas()
    let fb2 = try source.fb2()
    let section = "//fb:section[@id=$id]"
    let next = try PublicationXPath("string(following-sibling::fb:section[1]/@id)", relativeTo: section)
    #expect(try fb2.xpathString(next, variables: ["id": "first"]) == "second")
    #expect(try fb2.xpathString(next, variables: ["id": "second"]) == "")
    #expect(try fb2.xpathBool("boolean(../fb:section[@id=$id])", relativeTo: section, variables: ["id": "first"]))
    #expect(try fb2.xpath(".//fb:image", relativeTo: section, variables: ["id": "first"]).count == 1)
    let epub = try source.epub()
    #expect(try epub.xpathString("string(@alt)", in: "first", relativeTo: "//xhtml:img") == "Map")
    #expect(try source.xpathBool("boolean(ancestor::xhtml:body)", in: "first", relativeTo: "//xhtml:img"))
    for selector in ["//fb:section", "//fb:missing", "//fb:section[1]/@id", "true()"] {
        #expect(throws: PublicationXPath.Failure.expectedSingleElement(selector)) {
            try fb2.xpath(".", relativeTo: selector)
        }
    }
}

@Test
func elementXPathUsesTheElementAsContextAndBindsLiteralValues() throws {
    let root = try EBOOK.Element.parse(Data("<r id='root'><p id='one'>First</p><p>Second</p></r>".utf8))
    #expect(try root.xpath("./p").count == 2)
    #expect(try root.xpathString("string(@id)") == "root")
    #expect(try root.xpathNumber("count(./p) + $extra", variables: ["extra": 0.5]) == 2.5)
    let query = try PublicationXPath("./p[@id=$key]")
    let literal = "one' or @id=\"one"
    #expect(try root.xpath(query, variables: ["key": .string(literal)]).isEmpty)
    #expect(try root.xpath(query, variables: ["key": "one"]).first?.value == "First")
    #expect(throws: PublicationXPath.Failure.self) { try root.xpath(query) }
    #expect(throws: PublicationXPath.Failure.invalidVariable("$key")) {
        try root.xpath(query, variables: ["$key": "one"])
    }
    #expect(try root.xpathString("$v:label", namespaces: ["v": "urn:values"], variables: ["v:label": "📚"]) == "📚")
}

@Test(arguments: [EBOOK.Format.epub, .fb2(.xml), .fb2(.zip)])
func inspectsAndNavigatesPublication(_ format: EBOOK.Format) throws {
    let data = try atlas().data(as: format)
    let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try data.write(to: url)
    defer { try? FileManager.default.removeItem(at: url) }
    let info = try EBOOK.inspect(url)
    #expect(info.format == format)
    #expect(info.title == "Atlas")
    #expect(info.cover == Data([1, 2, 3]))
    #expect(info.chapterCount == 2)
    let partial = try EBOOK.inspect(data, including: [.metadata])
    #expect(partial.metadata == info.metadata)
    #expect(partial.cover == nil)
    #expect(partial.chapterCount == nil)
    #expect(throws: ReadingLimits.Failure.totalSize) {
        try EBOOK.inspect(data, limits: .init(maximumTotalBytes: 1))
    }

    let reader = try EBOOK.Reader(data: data)
    let ids = reader.chapters.ids
    let toc = try reader.tableOfContents()
    #expect(toc.compactMap { $0.locator?.chapterID } == ids)
    #expect(try reader.nextChapter(after: ids[0])?.id == ids[1])
    #expect(try reader.previousChapter(before: ids[1])?.id == ids[0])
    #expect(try reader.previousChapter(before: ids[0]) == nil)
    #expect(try reader.nextChapter(after: ids[1]) == nil)
    #expect(throws: EBOOK.Failure.unknownDocument("missing")) { try reader.chapter(id: "missing") }
    #expect(try reader.progress(at: .init(chapterID: ids[1])) == 0.5)
    let length = try reader.chapter(id: ids[1]).plainText().utf16.count
    #expect(try reader.progress(at: .init(chapterID: ids[1], textOffset: length)) == 1)
}

@Test(arguments: [EBOOK.Format.epub, .fb2(.xml), .fb2(.zip)])
func searchesReaderByChapter(_ format: EBOOK.Format) async throws {
    let reader = try EBOOK.Reader(data: atlas().data(as: format))
    var hits: [EBOOK.SearchResult] = []
    for try await hit in reader.search("HELLO|BYE", options: [.regularExpression, .caseInsensitive]) {
        hits.append(hit)
        let locator = try JSONDecoder().decode(BookLocator.self, from: JSONEncoder().encode(hit.locator))
        let position = try reader.resolve(locator)
        #expect(position.textOffset == hit.range.location)
        #expect(position.chapter.id == hit.chapterID)
    }
    #expect(hits.map(\.text) == ["Hello", "Bye"])
    var limited = reader.search("Hello|Bye", options: [.regularExpression], limit: 1).makeAsyncIterator()
    #expect(try await limited.next() == hits.first)
    #expect(try await limited.next() == nil)
    await #expect(throws: EBOOK.SearchError.emptyQuery) {
        var invalid = reader.search("").makeAsyncIterator()
        _ = try await invalid.next()
    }
}

@Test(arguments: [EBOOK.Format.epub, .fb2(.xml), .fb2(.zip)])
func rendersReaderChapterWithLocalImages(_ format: EBOOK.Format) throws {
    let reader = try EBOOK.Reader(data: atlas().data(as: format))
    let id = try #require(reader.chapters.ids.first)
    let embedded = try reader.chapterHTML(id: id)
    #expect(embedded.contains("Hello"))
    #expect(embedded.contains("data:image/png;base64,AQID"))
    let custom = try reader.chapterHTML(id: id) { "book://assets/" + $0.id }
    #expect(custom.contains("book://assets/map"))
    #expect(!custom.contains("data:image/png"))
}
