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
    #expect(try book.xpath("//img[@alt='Map']/@src", in: "first").first?.value == "../a/map.png")
    #expect(try fb2.xpath("/fb:FictionBook/fb:body/fb:section[1]//fb:image/@xlink:href").map(\.value) == ["#map"])
    #expect(try fb2.xpath("//section[last()]/@id").first?.value == "second")
    #expect(try fb2.xpath("//*[@id='first']//p/text()").map(\.value).contains("Hello"))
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
    #expect(throws: PublicationXPath.Failure.unknownPrefix("z")) { try root.xpath("//z:xyz") }
    for expression in ["", "/", "//", "//p[]", "//p[", "//p/@id/b", "count(//p)", "//p | //b"] {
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
