import EBOOK
import EBOOKCore
import EPUB
import FB2
import Foundation
import Testing

private func illustratedBook() throws -> EBOOK {
    let root = try EBOOK.Element.parse(
        Data(
            """
            <html xmlns="http://www.w3.org/1999/xhtml"><head><title>Chapter</title></head><body>
            <p>Text <img src="../b/map%202.png" alt="Second"/></p>
            <img src="../a/map.png" alt="First"/><p><img src="../b/map%202.png" alt="Repeat"/></p>
            </body></html>
            """.utf8
        )
    )
    return EBOOK(
        metadata: .init(title: "Maps", authors: ["Ada"], language: "en", identifier: "id"),
        documents: [.init(id: "intro", title: "Chapter", path: "text/intro.xhtml", root: root)],
        resources: [
            .init(id: "first", mediaType: .png, source: .file(path: "a/map.png", data: Data([1]))),
            .init(id: "second", mediaType: .png, source: .file(path: "b/map 2.png", data: Data([2]))),
            .init(id: "front", mediaType: .jpeg, source: .file(path: "c/map.jpg", data: Data([3]))),
            .init(id: "style", mediaType: .css, source: .file(path: "style.css", data: Data("p {}".utf8))),
        ],
        coverResourceID: "front"
    )
}

@Test
func extractsLocalResourcesInReadingOrderAcrossFormats() throws {
    let book = try illustratedBook()
    let epub = try EPUB(data: book.data(as: .epub))
    let fb2 = try FB2(data: book.data(as: .fb2(.zip)))
    let books: [any PublicationResourceProviding] = [
        book, epub, try book.epub(version: .epub2), fb2, try EBOOK(epub: epub), try EBOOK(fb2: fb2),
    ]
    for publication in books {
        let images = try publication.resources(matching: .images)
        #expect(Set(images.map(\.id)) == ["first", "second", "front"])
        #expect(try publication.extractResources(.cover).map(\.data) == [Data([3])])
        #expect(try publication.extractResources(.illustrations).map(\.data) == [Data([2]), Data([1])])
        #expect(try publication.extractResources(.stylesheets).map(\.data) == [Data("p {}".utf8)])
        #expect(try publication.extractResources(.mediaType(.jpeg)).map(\.id) == ["front"])
        #expect(try publication.extractResources(.audio).isEmpty)
    }
}

@Test
func resolvesBaseAndSVGImagesWithoutFetchingExternalResources() throws {
    var book = try illustratedBook()
    book.documents[0].root = try EBOOK.Element.parse(
        Data(
            """
            <html xmlns="http://www.w3.org/1999/xhtml"><head><base href="../a/"/></head>
            <body><img src="map.png"/><img src="https://example.org/map.png"/>
            <svg xmlns="http://www.w3.org/2000/svg" xmlns:l="http://www.w3.org/1999/xlink">
            <image l:href="../b/map%202.png#fragment"/></svg></body></html>
            """.utf8
        )
    )
    book.resources.append(.init(id: "remote", mediaType: .png, source: .remote(href: "https://example.org/map.png")))
    #expect(try book.resources(matching: .images).count == 3)
    let selected = try book.resources(matching: .illustrations)
    #expect(selected.map(\.id) == ["first", "second"])
    book.resources.removeAll()
    #expect(try selected.first?.data() == Data([1]))
}

@Test
func filtersMediaTypesAndPreservesOriginalMIME() throws {
    var book = try illustratedBook()
    let cases: [(ResourceFilter, EBOOK.MediaType, String)] = [
        (.fonts, "application/vnd.ms-opentype", "otf"),
        (.audio, "Audio/MPEG; codecs=mp3", "mp3"),
        (.video, .mp4Video, "mp4"),
        (.scripts, "application/javascript", "js"),
        (.documents, .pdf, "pdf"),
        (.mediaType(.heic), "IMAGE/HEIC", "heic"),
    ]
    book.documents = []
    for (filter, type, ext) in cases {
        book.resources = [.init(id: "asset", mediaType: type, source: .file(path: "file", data: Data([42])))]
        let asset = try #require(book.extractResources(filter).first)
        #expect(asset.mediaType.rawValue == type.rawValue)
        #expect(asset.mediaType.fileExtension == ext)
    }
}

@Test
func exportsNumberedFilesWithoutReplacingExistingData() throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: directory) }
    let book = try illustratedBook()
    let paths = try book.extractResources(.illustrations, to: directory)
    #expect(paths.map(\.lastPathComponent) == ["0001.png", "0002.png"])
    #expect(try paths.map { try Data(contentsOf: $0) } == [Data([2]), Data([1])])
    let first = try #require(paths.first)
    try Data([99]).write(to: first)
    #expect(throws: (any Error).self) { try book.extractResources(.illustrations, to: directory) }
    #expect(try Data(contentsOf: first) == Data([99]))
}

@Test
func defersDecodingUnreadableFB2ImagesUntilRequested() throws {
    let xml = """
        <FictionBook xmlns="http://www.gribuser.ru/xml/fictionbook/2.0" xmlns:l="http://www.w3.org/1999/xlink">
        <body><section><p><image l:href="#good"/></p></section></body>
        <binary id="bad" content-type="image/jpeg">?</binary>
        <binary id="good" content-type="image/png">AQ==</binary>
        </FictionBook>
        """
    let book = try FB2(data: Data(xml.utf8), mode: .recovery)
    let images = book.resources(matching: .images)
    let bad = try #require(images.first { $0.id == "bad" })
    #expect(try book.extractResources(.illustrations).map(\.data) == [Data([1])])
    #expect(throws: FB2.Failure.invalidResource("bad")) { try bad.data() }
}
