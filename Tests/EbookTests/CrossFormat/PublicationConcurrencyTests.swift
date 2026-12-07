import EBOOKCore
import EPUB
import FB2
import Foundation
import Testing

@Test func editsIndependentBookCopiesAcrossConcurrentTasks() async throws {
    let epub = try EPUB(
        version: .epub3,
        title: "Original",
        language: "en",
        contentDocuments: [
            .init(id: "intro", title: "Intro", blocks: [.init(content: [.text("Chapter text.")])])
        ]
    )
    let fb2 = try FB2(
        title: "Original",
        language: "en",
        authors: [.init(nickname: "Author")],
        sections: [
            .init(id: "intro", content: .blocks([.paragraph("Chapter text.")]))
        ]
    )
    let expectedEPUB = try epub.resourceData(id: "intro")
    try await withThrowingTaskGroup(of: Void.self) { group in
        for revision in 0..<16 {
            group.addTask {
                var epubCopy = epub
                var fb2Copy = fb2
                let title = "Edition \(revision)"
                try epubCopy.replaceTitle(with: title)
                try fb2Copy.replaceTitle(with: title)
                #expect(try epubCopy.resourceData(id: "intro") == expectedEPUB)
                #expect(try EPUB(data: epubCopy.data(), linkValidation: .onOpen).title == title)
                #expect(try FB2(data: fb2Copy.data(container: .zip)).title == title)
            }
            group.addTask {
                #expect(try epub.resourceData(id: "intro") == expectedEPUB)
                #expect(try epub.tableOfContents().first?.title == "Intro")
                #expect(epub.linkDiagnostics().isEmpty)
                #expect(fb2.textSection(id: "intro")?.paragraphs.first?.plainText == "Chapter text.")
                let epubCopy = try EPUB(data: epub.data(), linkValidation: .onOpen)
                let fb2Copy = try FB2(data: fb2.data(container: .zip))
                #expect(epubCopy.title == "Original")
                #expect(fb2Copy.title == "Original")
            }
        }
        try await group.waitForAll()
    }
    #expect(epub.title == "Original")
    #expect(fb2.title == "Original")
}
