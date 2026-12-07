import EBOOK
import EBOOKCore
import EPUB
import FB2
import Foundation
import Testing

@Test
func ebookBuilderAddsAnIllustratedChapterAndFluentEditingKeepsReferences() throws {
    let image = Data([1, 2, 3])
    let replacement = Data([3, 2, 1])
    let builder = EBOOK.Builder(title: "Book", authors: ["Author"], language: "en")
    let source =
        try builder
        .addChapter(
            id: "chapter",
            title: "Chapter",
            path: "text/chapter.xhtml",
            content: [
                .element(.init("p", text: "Text"))
            ]
        )
        .addIllustration(
            id: "map",
            data: image,
            mediaType: .png,
            path: "images/Old map.png",
            to: "chapter",
            alternativeText: "Map"
        )
        .setCover(resourceID: "map")
        .build()

    let edited =
        try source
        .editingChapter(id: "chapter") {
            $0.title = "Edited chapter"
            $0.content.append(.element(.init("p", text: "Added paragraph")))
        }
        .replacingIllustration(id: "map", with: replacement)

    #expect(source.documents.first?.title == "Chapter")
    #expect(source.resources.first?.source == .file(path: "images/Old map.png", data: image))
    #expect(edited.resources.first?.source == .file(path: "images/Old map.png", data: replacement))

    let epub = try EPUB(data: edited.data(as: .epub), linkValidation: .onOpen)
    #expect(epub.coverImage?.id == "map")
    #expect(try epub.tableOfContents().map(\.title) == ["Edited chapter"])
    let chapter = try epub.xhtml(resourceID: "chapter")
    #expect(chapter.blocks.map(\.plainText).contains("Added paragraph"))
    #expect(
        chapter.contentBlocks.contains {
            if case let .image(image) = $0 {
                image.source == "../images/Old%20map.png" && image.alternativeText == "Map"
            } else {
                false
            }
        }
    )

    let fb2 = try edited.fb2()
    #expect(fb2.coverImageReferences == ["#map"])
    #expect(fb2.imageReferences.contains("#map"))
    #expect(try fb2.resourceData(id: "map") == replacement)

    #expect(throws: EBOOK.Failure.duplicateID("chapter")) {
        try builder.addChapter(id: "chapter", title: "Duplicate")
    }
    #expect(throws: EBOOK.Failure.unknownDocument("missing")) {
        try builder.addIllustration(id: "unused", data: image, mediaType: .png, to: "missing")
    }
    #expect(builder.build().documents == source.documents)
    #expect(builder.build().resources == source.resources)
}

@Test
func fluentEditsWorkOnAnImportedFB2Section() throws {
    let sourceFB2 = try FB2.Builder(title: "Book", language: "en", authors: [.init(nickname: "Author")])
        .addSection(id: "intro", title: "Introduction", blocks: [.paragraph("Original")])
        .addSection(
            id: "second",
            title: "Second",
            blocks: [
                .richParagraph([.text("Second chapter")], attributes: ["id": "second-text"])
            ]
        )
        .build()
    let source = try EBOOK(fb2: sourceFB2)
    #expect(source.documents.map(\.id) == ["intro", "second"])
    #expect(source.documents.map(\.mediaType) == [.xhtml, .xhtml])
    let edited = try EBOOK.Builder(editing: source)
        .editElement(id: "second-text", in: "second") { $0.children = [.text("Edited second chapter")] }
        .addIllustration(
            id: "map",
            data: Data([1, 2, 3]),
            mediaType: .png,
            to: "second",
            alternativeText: "Map"
        )
        .addChapter(id: "third", title: "Third", content: [.element(.init("p", text: "Third chapter"))])
        .build()

    let fb2 = try edited.fb2()
    #expect(fb2.textSection(id: "second")?.paragraphs.first?.plainText == "Edited second chapter")
    #expect(fb2.textBodies.first?.sections.map(\.id) == ["intro", "second", "third"])
    #expect(fb2.imageReferences == ["#map"])
    #expect(sourceFB2.imageReferences.isEmpty)
    let epub = try EPUB(data: edited.data(as: .epub), linkValidation: .onOpen)
    #expect(try epub.tableOfContents().last?.title == "Third")
}

@Test
func fluentChapterEditsUpdateTheImportedEPUBNavigation() throws {
    let input = try EBOOK.Builder(title: "Book")
        .addChapter(id: "original", title: "Original", content: [.element(.init("p", text: "Original text"))])
        .build()
        .epub()

    let edited = try EBOOK(epub: input)
        .addingChapter(
            id: "extra",
            title: "Extra",
            content: [
                .element(
                    .init("section", attributes: ["id": "intro"], children: [.element(.init("p", text: "More text"))])
                )
            ]
        )
        .addingIllustration(id: "map", data: Data([1, 2, 3]), mediaType: .png, to: "extra", inElement: "intro")
        .editingElement(id: "intro", in: "extra") { $0[child: "p"]?.children = [.text("Edited text")] }
        .editingChapter(id: "original") { $0.title = "Renamed" }
        .epub()

    #expect(try edited.tableOfContents().map(\.title) == ["Renamed", "Extra"])
    #expect(edited.resources.contains { $0.id == "map" })
    #expect(edited.linkDiagnostics().isEmpty)
}

@Test
func typedEbookFieldsRoundTripThroughAnEPUB() throws {
    var book = try EBOOK.Builder(title: "Book")
        .addChapter(id: "main", title: "Chapter")
        .addChapter(id: "appendix", title: "Appendix", readingOrder: .nonLinear)
        .addChapter(id: "aux", title: "Auxiliary", readingOrder: .outsideReadingOrder)
        .addIllustration(id: "map", data: Data([1, 2, 3]), mediaType: .png, to: "main")
        .setCover(resourceID: "map")
        .build()
    let uncommonRole = PublicationMetadata.Contributor.Role(rawValue: "aui")
    let customType = EBOOK.MediaType(rawValue: "application/vnd.example.data")
    book.metadata.contributors = [
        .init(name: "Editor", roles: [.editor, uncommonRole], isCreator: false)
    ]
    book.resources.append(
        .init(id: "custom", mediaType: customType, source: .file(path: "assets/data.bin", data: Data([42])))
    )

    let reopened = try EBOOK(data: book.data(as: .epub), as: .epub)
    #expect(reopened.metadata.contributors.first?.roles == [.editor, uncommonRole])
    #expect(reopened.documents.map(\.readingOrder) == [.linear, .nonLinear, .outsideReadingOrder])
    #expect(reopened.resources.first { $0.id == "map" }?.mediaType == .png)
    #expect(reopened.resources.first { $0.id == "map" }?.properties == [.coverImage])
    #expect(reopened.resources.first { $0.id == "custom" }?.mediaType == customType)
}
