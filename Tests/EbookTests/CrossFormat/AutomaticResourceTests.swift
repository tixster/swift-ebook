import EBOOK
import EPUB
import FB2
import Foundation
import Testing

private let picture = Data([137, 80, 78, 71, 13, 10, 26, 10])
private let sound = Data("ID3example".utf8)
private let movie = Data("0000ftypmp42".utf8)

@Test func automaticResourcesWithoutBuilderOrDSL() throws {
    var blocks: [BookBlock] = [.paragraph("Start")]
    blocks.append(.image(data: picture, attributes: ["class": "wide", "alt": "Lake", "src": "ignored"]))
    blocks.append(.image(data: picture, alternativeText: "Again", attributes: ["width": "300"]))
    let book = try EBOOK(metadata: .init(title: "Trip", language: "en"))
        .addingChapter(id: "first", title: "First", path: "text/first.xhtml", blocks: blocks)
        .addingChapter(id: "second", title: "Second", content: [.image(data: picture)])
        .settingCover(data: picture, attributes: ["class": "cover", "alt": "Photo", "title": "Front"])
    #expect(book.resources.count == 1)
    #expect(book.coverResourceID == "first-image-1")
    #expect(book.documents[0].content[1].element?.attributes["class"] == "wide")
    #expect(book.documents[0].content[1].element?.attributes["src"] == "../images/first-image-1.png")
    #expect(book.documents[0].content[2].element?.attributes["width"] == "300")
    let rebuilt = try book.documents[0].replacingBlocks(book.documents[0].blocks)
    #expect(rebuilt.content == book.documents[0].content)
    #expect(book.documents[1].content[0].element?.attributes["src"] == "images/first-image-1.png")
    let epub = try EPUB(data: book.data(as: .epub), linkValidation: .onOpen)
    #expect(epub.coverImage?.id == book.coverResourceID)
    let cover = try EBOOK.Element.parse(epub.resourceData(id: "cover-page-1"))
    #expect(cover[child: "body"]?[child: "img"]?.attributes["class"] == "cover")
    #expect(cover[child: "body"]?[child: "img"]?.attributes["src"] == "../images/first-image-1.png")
    let fb2 = try book.fb2()
    #expect(fb2.coverImageReferences == ["#first-image-1"])
    let xml = String(decoding: try fb2.data(), as: UTF8.self)
    #expect(xml.contains("alt=\"Photo\""))
    #expect(xml.contains("alt=\"Lake\""))
}

@Test func automaticStylesFontsMediaAndAttachments() throws {
    let font = Data("wOF2test".utf8)
    let pdf = Data("%PDF-1.6".utf8)
    let book = try EBOOK.Builder(title: "Trip", language: "en")
        .addFont(data: font, family: "Test")
        .addChapter(id: "a", title: "A", path: "text/part/a.xhtml") {
            BookBlock.audio(data: sound, fallback: "Listen")
            BookBlock.video(data: movie, fallback: "Watch")
            BookBlock.attachment(data: pdf, label: "Read")
        }
        .addStylesheet("body { font-family: Test }", to: "a")
        .addFont(data: font, family: "Test")
        .addResource(data: pdf)
        .addChapter(id: "b", title: "B", content: [.audio(data: sound), .video(data: movie)])
        .build()
    #expect(book.resources.count == 6)
    #expect(book.documents[0].root[child: "head"]?.elements.filter { $0.name == "link" }.count == 2)
    #expect(book.documents[1].root[child: "head"]?.elements.filter { $0.name == "link" }.count == 1)
    #expect(book.documents[0].content[0].element?.attributes["src"] == "../../audio/a-audio-1.mp3")
    #expect(book.documents[1].content[1].element?.attributes["src"] == "video/a-video-1.mp4")
    #expect(book.documents[0].content[2].element?.attributes["href"] == "../../attachments/a-attachment-1.pdf")
    let epub = try EPUB(data: book.data(as: .epub), linkValidation: .onOpen)
    let css = String(decoding: try epub.resourceData(id: "style-1"), as: UTF8.self)
    #expect(css.contains("../fonts/font-1.woff2"))
    #expect(try epub.resourceData(id: "font-1") == font)
    let fb2 = try book.fb2()
    #expect(try fb2.resourceData(id: "a-audio-1") == sound)
    #expect(String(decoding: try fb2.data(), as: UTF8.self).contains("Listen"))
}

@Test func automaticNotesHaveUsableBacklinks() throws {
    let book = try EBOOK(metadata: .init(title: "Trip", language: "en"))
        .addingChapter(
            id: "a",
            title: "A",
            path: "text/part/a.xhtml",
            blocks: [
                .paragraph([.text("Read"), .footnote("Details")])
            ]
        )
    let epub = try EPUB(data: book.data(as: .epub), linkValidation: .onOpen)
    let href = try #require(book.documents[0].content.first?.element?.elements.first?.attributes["href"])
    let note = try epub.resolveNote(.init(.link, attributes: ["href": href]), from: "a")
    #expect(note.note.blocks.map(\.plainText) == ["Details"])
    #expect(note.backlinks.count == 1)
    let fb2 = try book.fb2()
    let reference = try #require(
        fb2.textBodies.first?.sections.first?.paragraphs.flatMap(\.content).compactMap {
            if case let .element(link) = $0, link.linkRole == .noteReference { link } else { nil }
        }.first
    )
    let result = try fb2.resolveNote(reference)
    #expect(result.note.blocks.map(\.plainText) == ["Details"])
    #expect(result.backlinks.count == 1)
}

@Test func rawDocumentsResolveOnExportAndRejectMismatchedTypes() throws {
    let book = EBOOK(
        metadata: .init(title: "Trip", language: "en"),
        documents: [
            .init(id: "a", title: "A", content: [.image(data: picture)])
        ]
    )
    #expect(try book.epub().resourceData(id: "a-image-1") == picture)
    #expect(try book.fb2().resourceData(id: "a-image-1") == picture)
    #expect(throws: EBOOK.Failure.self) { try book.settingCover(data: sound) }
    #expect(throws: EBOOK.Failure.self) { try book.addingFont(data: picture, family: "Bad") }
    #expect(throws: EBOOK.Failure.self) { try book.addingIllustration(data: Data([1]), to: "a") }
    #expect(book.resources.isEmpty)
}

@Test func standaloneChaptersAndExplicitIllustrations() throws {
    let chapter = try EBOOK.Document(id: "a", title: "Test", blocks: [.image(data: picture)])
    let book = try EBOOK.Builder(title: "Trip", language: "en")
        .setCover(data: picture)
        .addChapter(chapter)
        .addIllustration(data: picture, to: "a", attributes: ["style": "width:100%"])
        .addIllustration(id: "named", data: picture, to: "a", attributes: ["class": "named"])
        .build()
    #expect(book.resources.map(\.id) == ["cover-1", "named"])
    #expect(book.documents[0].content[1].element?.attributes["style"] == "width:100%")
    #expect(book.documents[0].content[2].element?.attributes["class"] == "named")
    #expect(book.documents[0].content[2].element?.attributes["src"] == "images/named.png")
    #expect(try book.epub().coverImage?.id == "cover-1")
}

@Test func mediaSignaturesRecognizeCommonStreamingFormats() {
    #expect(PublicationMediaType.detect(from: Data([0xff, 0xfb, 0x90, 0x64])) == .mp3)
    #expect(PublicationMediaType.detect(from: Data([0xff, 0xf1, 0x50, 0x80])) == .aac)
    let ogg = Data("OggS".utf8) + Data(repeating: 0, count: 22) + Data([1, 8])
    #expect(PublicationMediaType.detect(from: ogg + Data("OpusHead".utf8)) == .oggAudio)
    let webm = Data([0x1a, 0x45, 0xdf, 0xa3, 0x42, 0x82, 0x84]) + Data("webm".utf8)
    #expect(PublicationMediaType.detect(from: webm) == .webmVideo)
}

@Test func multipleNotesInOneParagraphReturnToTheirTextInFB2() throws {
    let book = try EBOOK(metadata: .init(title: "Trip", language: "en"))
        .addingChapter(
            id: "a",
            title: "A",
            blocks: [
                .paragraph([.text("A"), .footnote("Alpha"), .text("B"), .footnote("Beta")])
            ]
        )
    let fb2 = try book.fb2()
    let references = try #require(
        fb2.textBodies.first?.sections.first?.paragraphs.flatMap(\.content).compactMap {
            if case let .element(link) = $0, link.linkRole == .noteReference { link } else { nil }
        }
    )
    #expect(references.count == 2)
    for reference in references {
        #expect(try fb2.resolveNote(reference).backlinks.count == 1)
    }
}
