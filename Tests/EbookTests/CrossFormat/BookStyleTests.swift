import EBOOK
import EPUB
import FB2
import Testing

#if canImport(FoundationEssentials)
    import FoundationEssentials
#else
    import Foundation
#endif

private let lead = BookStyle().fontFamily("Book \"A\"").fontSize(.em(1.1)).fontWeight(.bold)
    .lineHeight(1.6).letterSpacing(.px(1)).textIndent(.pt(12)).textAlignment(.justify)
    .foregroundColor(.hex("333333")).backgroundColor(.white)

@Test func mergesAndRemovesCSSDeclarations() {
    let modified = BookBlock.paragraph("Text")
        .style("background: url('data:image/png;base64,abc'); FONT-SIZE: 10px; --Case: 'a;b'")
        .style(lead).fontSize(.rem(2)).italic().underline().removeStyle(.fontWeight)
    let style = modified.inlineStyle
    #expect(style[.fontSize] == "2rem")
    #expect(style[.fontWeight] == nil)
    #expect(style[.fontFamily] == "\"Book \\\"A\\\"\"")
    #expect(style[.color] == "#333333")
    #expect(style.css.contains("data:image/png;base64,abc"))
    #expect(style.css.contains("--Case: 'a;b'"))
    #expect(!style.css.contains("10px"))
    #expect(lead[.fontSize] == "1.1em")
    #expect(modified.clearStyles() == .paragraph("Text"))
}

@Test func composesBlockAndImageModifiers() {
    let block = BookBlock.image(source: "art.png", alternativeText: "Lake")
        .id("art").class("center").classes(["wide", "center"]).class("missing", when: false)
        .removeClass("wide").attribute("data-index", "1").title("Map").removeAttribute("title")
        .hidden().hidden(false).language(.english).direction(.leftToRight)
        .width(.percent(100)).height(.auto).maxWidth(.px(800)).margin(.vertical, .em(1))
        .padding(.all, .px(8)).borderRadius(.px(12)).display(.block)
    #expect(block.markupAttributes["class"] == "center")
    #expect(block.markupAttributes["hidden"] == nil)
    #expect(block.markupAttributes["title"] == nil)
    #expect(block.markupAttributes["xml:lang"] == "en")
    #expect(block.inlineStyle[.width] == "100%")
    #expect(block.inlineStyle.css.contains("margin-bottom: 1em"))
    #expect(block.plainText == "Lake")
}

private let sheet = BookStylesheet().rule(.body, style: lead)
    .rule(.class("intro"), style: .init().bold())
    .rule(.id("cover"), style: .init().width(.percent(100)))
    .rule(.element("blockquote"), style: .init().margin(.horizontal, .em(2)))

private let section = BookBlock.section(blocks: [
    .paragraph([.text("A "), .text("word").bold().italic().foregroundColor(.red)])
        .class("intro").widows(2).orphans(3).pageBreakInside(.avoid)
]).id("start").epubType(.chapter).role(.docChapter).ariaLabel("First & last")
    .pageBreakBefore(.always).pageBreakAfter(.avoid)

@Test(arguments: [EPUB.Version.epub2, .epub3])
func typedStylesInNativeEPUB(_ version: EPUB.Version) throws {
    let book = try EPUB.Builder(title: "Book", language: .english, version: version)
        .addStylesheet(sheet).addChapter(id: "one", title: "One", blocks: [section]).build()
    let reopened = try EPUB(data: book.data(), linkValidation: .onOpen)
    let xml = String(decoding: try reopened.resourceData(id: "one"), as: UTF8.self)
    #expect(xml.contains("epub:type=\"chapter\"") == (version == .epub3))
    #expect(xml.contains("aria-label=\"First &amp; last\""))
    #expect(xml.contains("page-break-before: always"))
    #expect(xml.contains("widows: 2"))
    #expect(xml.contains("color: red"))
    #expect(String(decoding: try reopened.resourceData(id: "style-1"), as: UTF8.self) == sheet.css)
}

@Test func typedStylesInFB2() throws {
    let block = BookBlock.paragraph([.text("Test").bold().italic().foregroundColor(.red)]).textIndent(.em(2))
    let book = try FB2(
        title: "Test",
        language: .english,
        authors: [.init(nickname: "Ada")],
        chapters: [.init(title: "One", blocks: [block])]
    ).addingStylesheet(sheet)
    let xml = String(decoding: try book.data(), as: UTF8.self)
    #expect(xml.contains("<strong><emphasis>Test</emphasis></strong>"))
    #expect(xml.contains("text-indent: 2em"))
    #expect(xml.contains("blockquote"))
}

@Test func extractsRepeatedStylesAndPreservesReferences() throws {
    let input: [BookBlock] = [
        .paragraph("One").class("intro").bold(),
        .paragraph("Two").bold(),
        .paragraph("Three").italic(),
        .paragraph("Four").style("background: url(#map)"),
        .paragraph("Five").style("background: url(#map)"),
    ]
    let book = try EBOOK.Builder(title: "Test", language: .english)
        .addStylesheet(".book-style-1 { color: green }")
        .addChapter(id: "one", title: "One", blocks: input).build()
    let result = try book.optimized(options: [.extractRepeatedStyles])
    #expect(result.report.extractedStyles == 1)
    #expect(try result.book.optimized(options: [.extractRepeatedStyles]).report.extractedStyles == 0)
    #expect(book.resources.count == 1)
    let native = try book.epub().extractingRepeatedStyles()
    for epub in [native, try result.book.epub()] {
        let xml = String(decoding: try epub.resourceData(id: "one"), as: UTF8.self)
        #expect(xml.contains("intro book-style-2"))
        #expect(!xml.contains("font-weight: bold"))
        #expect(xml.contains("font-style: italic"))
        #expect(xml.contains("background: url(#map)"))
        #expect(try epub.resources(matching: .stylesheets).count == 2)
    }
}

@Test func stylesElementsTextCellsAndGeneratedClasses() throws {
    let cell = BookBlock.Cell([.text("Price")]).textAlignment(.right)
    #expect(cell.attributes["style"] == "text-align: right")
    let text = TextBlock(content: [.text("Read")]).class("intro").attribute("data-n", "2")
    #expect(text.markupAttributes["data-n"] == "2")
    let element = EBOOK.Element("p", text: "Word").style(lead).removeStyle(.fontFamily).id("p1")
    #expect(element.id == "p1")
    #expect(element.inlineStyle[.fontFamily] == nil)
    let poem = BookBlock.poem(stanzas: [[.init(content: [.text("Verse")])]]).class("accent")
    let document = try EBOOK.Document(id: "poem", title: "Poem", blocks: [poem])
    #expect(document.blocks.last == poem)
    #expect(document.content.last?.element?.attributes["class"] == "poem accent")
}

@Test func customSelectorsAndExtractionThreshold() throws {
    let css = BookStylesheet().rule(.class("a.b"), style: .init().italic()).css
    #expect(css == ".a\\2e b { font-style: italic }")
    let original = try EBOOK(metadata: .init(title: "Book")).addingChapter(
        title: "One",
        blocks: [
            .paragraph("A").bold(), .paragraph("B").bold(),
        ]
    )
    #expect(try original.extractingRepeatedStyles(minimumOccurrences: 3).resources.isEmpty)
}

@Test func decorativeSeparatorsAndChapterBorders() throws {
    let png = Data([137, 80, 78, 71, 13, 10, 26, 10])
    let title = BookStyle().textAlignment(.center).borderBottom(width: .px(1), style: .solid)
    #expect(title[.borderBottom] == "1px solid currentColor")
    #expect(title.borderBottom(width: .pt(2), style: .dashed, color: .red)[.borderBottom] == "2pt dashed red")
    #expect(BookBlock.separator(.line) == .separator)
    let book = try EBOOK.Builder(title: "Book", authors: ["Ada"], language: .english)
        .applyTheme(BookTheme().chapterTitle(title))
        .addChapter(id: "one", title: "One", blocks: [
            .separator(.line), .separator(.text("***")), .separator(.text("–––")),
            .separator(.image(data: png)).width(.percent(25)),
        ]).build()
    let epub = try book.epub()
    let xml = String(decoding: try epub.resourceData(id: "one"), as: UTF8.self)
    let sheetData = try epub.resources(matching: .stylesheets).first?.data()
    let css = String(decoding: try #require(sheetData), as: UTF8.self)
    #expect(css.contains("h1 { text-align: center; border-bottom: 1px solid currentColor }"))
    #expect(xml.contains("<h1"))
    #expect(xml.contains("<hr"))
    #expect(xml.contains("text-align: center"))
    #expect(xml.contains("margin-left: auto"))
    #expect(xml.contains("margin-right: auto"))
    #expect(xml.contains("width: 25%"))
    #expect(xml.contains("<img"))
    let fb2 = String(decoding: try book.fb2().data(), as: UTF8.self)
    #expect(fb2.components(separatedBy: "────────────").count == 3)
    #expect(fb2.contains("***"))
    #expect(fb2.contains("–––"))
    #expect(fb2.contains("<image"))
    #expect(fb2.contains(png.base64EncodedString()))
    let markdown = book.markdown()
    #expect(markdown.hasPrefix("# One\n\n---\n\n---"))
    #expect(markdown.contains(#"\*\*\*"#))
    #expect(markdown.contains("–––"))
    #expect(markdown.contains("data:image/png"))
}

@Test func chapterBorderFallbackRespectsScopeAndOverrides() throws {
    let book = try EBOOK.Builder(title: "Book", authors: ["Ada"], language: .english)
        .addChapter(id: "one", title: "One", blocks: [.paragraph("First")])
        .addChapter(id: "two", title: "Two", blocks: [.paragraph("Second")])
        .addStylesheet(BookTheme().chapterTitle(.init().borderBottom()).stylesheet, to: "two")
        .build()
    #expect(book.markdown() == "# One\n\nFirst\n\n# Two\n\n---\n\nSecond\n")
    let native = try book.fb2()
    let xml = String(decoding: try native.data(), as: UTF8.self)
    #expect(xml.contains("Two</p><p style=\"text-align: center\">────────────</p></title>"))
    let restored = try EBOOK(fb2: native)
    #expect(restored.chapters.map(\.title) == ["One", "Two"])
    #expect(restored.navigation.map(\.title) == ["One", "Two"])

    for style in [BookStyle().borderBottom(style: .none), BookStyle().borderBottom(width: .px(0))] {
        let disabled = try book.applyingTheme(BookTheme().chapterTitle(style))
        #expect(!disabled.markdown().contains("---"))
        #expect(!String(decoding: try disabled.fb2().data(), as: UTF8.self).contains("────────────"))
    }
}
