import EBOOK
import EPUB
import FB2
import Foundation
import Testing
import ZIPFoundation

private func optimizationBook() throws -> EBOOK {
    let image = Data(repeating: 33, count: 4096)
    let book = try EBOOK.Builder(title: "Atlas", authors: ["A"], language: .english)
        .addChapter(id: "empty", title: "Empty", content: [.element(.init(.p, text: "  "))])
        .addChapter(
            id: "intro",
            title: "Intro",
            path: "text one/intro.xhtml",
            content: [
                .comment("obsolete"), .element(.init(.p, children: [.element(.init(.span, text: "Map"))])),
                .element(.init(.img, attributes: [.src: "../art/copy.png", .alt: "Art"])),
            ]
        ).build()
    var result = book
    result.resources = [
        .init(id: "original", mediaType: .png, source: .file(path: "art/first map.png", data: image)),
        .init(id: "duplicate", mediaType: .png, source: .file(path: "art/copy.png", data: image)),
        .init(id: "extra", mediaType: .jpeg, source: .file(path: "unused.jpg", data: Data([2]))),
    ]
    result.navigation = [
        .init(title: "Empty", target: "empty.xhtml"),
        .init(title: "Intro", target: "text%20one/intro.xhtml"),
    ]
    result.coverResourceID = "original"
    return result
}

@Test
func optimizationPreservesReferencesAndReadingContent() throws {
    let book = try optimizationBook()
    let options: EBOOK.OptimizationOptions = [
        .deduplicateResources, .removeUnusedResources, .normalizePaths, .cleanMarkup, .removeEmptyChapters,
    ]
    let result = try book.optimized(options: options)
    #expect(result.report.savedBytes > 4096)
    #expect(result.report.cleanedNodes == 2)
    #expect(result.report.removedChapters == ["empty"])
    #expect(result.report.redirectedIDs == ["duplicate": "original"])
    #expect(result.book.resources.map(\.id) == ["original"])
    #expect(result.book.navigation.first?.target == "text-one/intro.xhtml")
    #expect(result.book.plainText() == book.plainText())
    #expect(try result.book.xpath("//xhtml:img/@src", in: "intro").first?.value == "../art/first-map.png")
    #expect(try result.book.optimized(options: options).report.savedBytes == 0)
    #expect(book.resources.count == 3)
    #expect(book.documents.count == 2)
    let epub = try EPUB(data: result.book.data(as: .epub), linkValidation: .onOpen)
    #expect(epub.linkDiagnostics().isEmpty)
    #expect(try epub.tableOfContents().first?.target?.path == "text-one/intro.xhtml")
    #expect(try epub.extractResources(.illustrations).first?.id == "original")
    #expect(try result.book.fb2().linkDiagnostics.isEmpty)
}

@Test
func optimizationRewritesCSSAndKeepsLinkedOrScriptedContent() throws {
    var book = try optimizationBook()
    book.documents[1].content.append(.element(.init(.a, text: "Link", attributes: [.href: "../empty.xhtml"])))
    book.documents[1].root[child: .head]?.children.append(
        .element(.init(.link, attributes: [.rel: "stylesheet", .href: "../styles/main.css"]))
    )
    book.resources.append(
        .init(
            id: "css",
            mediaType: .css,
            source: .file(path: "styles/main.css", data: Data("p{background:url('../art/copy.png#fig')}".utf8))
        )
    )
    let result = try book.optimized(options: [
        .deduplicateResources, .normalizePaths, .removeEmptyChapters, .removeUnusedResources,
    ])
    #expect(result.book.documents.count == 2)
    #expect(
        try result.book.usages(of: "original").contains {
            $0.source == .stylesheet("css") && $0.reference == "../art/first-map.png#fig"
        }
    )
    book.documents[1].content.append(.element(.init(.script, text: "use('unused.jpg')")))
    let safe = try book.optimized(options: [.removeUnusedResources, .deduplicateResources])
    #expect(safe.report.blockers == ["intro"])
    #expect(safe.book.resources == book.resources)
}

@Test(arguments: [EBOOK.Format.epub, .fb2(.zip)])
func selectsZIPCompressionAndReopensBothVariants(_ format: EBOOK.Format) throws {
    let book = try optimizationBook().optimized(options: [.removeEmptyChapters]).book
    let stored = try book.data(as: format, compression: .stored)
    let compressed = try book.data(as: format, compression: .deflate)
    #expect(stored.count > compressed.count)
    let archive = try Archive(data: stored, accessMode: .read)
    #expect(archive.allSatisfy { $0.compressedSize == $0.uncompressedSize })
    #expect(try EBOOK(data: stored).plainText() == EBOOK(data: compressed).plainText())
}

@Test
func normalizingPathsAvoidsCollisionsAndRejectsDuplicateIDs() throws {
    var book = try optimizationBook()
    book.resources.append(
        .init(id: "distinct", mediaType: .png, source: .file(path: "art/first-map.png", data: Data([77])))
    )
    let result = try book.optimized(options: [.normalizePaths, .deduplicateResources])
    #expect(result.book.resources.first?.source == book.resources.first?.source)
    #expect(try result.book.xpath("//xhtml:img/@src", in: "intro").first?.value == "../art/first%20map.png")
    #expect(try result.book.epub().linkDiagnostics().isEmpty)
    book.resources.append(
        .init(id: "distinct", mediaType: .png, source: .file(path: "different.png", data: Data([78])))
    )
    #expect(throws: EBOOK.Failure.duplicateID("distinct")) { try book.optimized(options: .removeUnusedResources) }
}
