# Authoring and converting books

Build a publication once, revise its content, and export it in either format.

The builder and `PublicationMetadata` accept `LanguageTag` and
`PublicationIdentifier`. Use `.english` or supply a full BCP 47 tag with
`.init(rawValue: "zh-Hant-TW")`. To set a book's primary ISBN, pass
`identifier: .isbn("9780306406157")`. Read the ordered values through
`metadata.languageTags` and `metadata.publicationIdentifiers`.

Omit the ID when creating a `BookChapter` or calling `addingChapter(title:blocks:)`
to assign the first available `chapter-N` ID. An input chapter keeps its
optional ID. The resulting book contains the resolved identifiers. Linear chapters
get navigation entries and default to `chapter-N.xhtml`. You can also pass an
`EPUB.XHTMLDocument` to `addingChapter` to keep its complete markup.

Chapters built from blocks start with an `<h1>` containing the chapter title.
An existing first heading keeps its text and level. Pass `includeTitleHeading: false`
to skip the generated heading while keeping the EPUB table of contents entry.
Complete XHTML documents keep their original headings.

FB2 uses the first heading as the section title, or generates one from the
chapter title by default. With `includeTitleHeading: false` and no leading heading,
the section has no title and may be absent from the reader's table of contents.

## Register chapter resources

You can create a chapter from an array, a result builder or XML nodes.
The following example uses ordinary Swift arrays.

```swift
import EBOOK
import Foundation

func makeGuide(map: Data, voice: Data, clip: Data, pdf: Data, font: Data) throws -> EBOOK {
    var blocks: [BookBlock] = [.paragraph([.text("Start here."), .footnote("At the north gate.")])]
    blocks.append(.image(data: map, alternativeText: "Map", attributes: ["class": "wide"]))
    blocks.append(.audio(data: voice, fallback: "Spoken directions"))
    blocks.append(.video(data: clip, mediaType: .mp4Video, fallback: "Route preview"))
    blocks.append(.attachment(data: pdf, label: "Trail guide"))

    let chapter = try EBOOK.Document(id: "route", title: "Route", path: "text/route.xhtml", blocks: blocks)
    return try EBOOK(metadata: .init(title: "Guide", language: "en"))
        .addingChapter(chapter)
        .addingFont(data: font, family: "Guide")
        .addingStylesheet("body { font-family: Guide } .wide { max-width: 100% }", to: "route")
        .settingCover(data: map, attributes: ["alt": "Region", "class": "front"])
}
```

For a PNG map, the first chapter image gets ID `route-image-1` and path
`images/route-image-1.png`. Its chapter link is `../images/route-image-1.png`.
Numbering skips occupied IDs and paths. The cover reuses the same bytes,
with independent tag attributes. The generated `src` takes precedence over
a custom value. A nonempty `alternativeText` takes precedence over `alt`.

- Supply `mediaType:` for unrecognized or ambiguous signatures. Detection
  uses file headers and does not validate the entire payload.
- Automatic registration reuses local files with identical bytes and media type.
  Stylesheets are reused in the generated styles directory so relative URLs keep
  their meaning. Explicitly named illustrations retain their own identity.
- Use `addingResource(data:mediaType:)` to embed an unlinked file.
  A font creates a linked stylesheet with an `@font-face` rule. Select its family
  in your CSS. Omit `to:` to link styles to current and future XHTML chapters.
- Use `RichText.footnote(_:)` for a short note or `Note.reference()` for rich
  content. References in the same chapter addition share a numbered entry
  for each note ID. Notes are stored in a supplementary document.
- Both `addingChapter` and `editingChapter` resolve pending resources.
  If you assign documents directly, call `try book.resolvingResources()`
  to inspect the registered resources before export. Export resolves them on a copy.
- The builder equivalents are `addChapter`, `addIllustration`, `addResource`,
  `addFont`, `addStylesheet` and `setCover`. To link an existing image by URL
  use `BookBlock.image(source:alternativeText:)`.

EPUB includes a non-linear XHTML cover page when cover attributes are supplied.
FB2 uses its native cover image with supported attributes (`id`, `alt`, `title`).
Use PNG, JPEG or GIF for images that must display in both formats. FB2 exports
audio and video as binaries with fallback text or links, without an HTML player.
FB2 stylesheets apply to the book and reader support for embedded fonts varies.

## Choose an explicit illustration ID

To choose a resource ID for later use as a cover, add the illustration explicitly.

```swift
import EBOOK
import Foundation

func makeBook(mapPNG: URL) throws -> EBOOK {
    let map = try Data(contentsOf: mapPNG)
    return try EBOOK.Builder(title: "Field Notes", authors: ["Alex Rivera"], language: .english)
        .addChapter(id: "intro", title: "Introduction", path: "text/intro.xhtml", content: [
            .element(.init("p", attributes: ["id": "opening"], children: [
                .text("Bring a "),
                .element(.init("em", text: "paper map")),
                .text(".")
            ]))
        ])
        .addIllustration(
            id: "map", data: map, mediaType: .png, path: "images/map.png",
            to: "intro", alternativeText: "Map showing the route"
        )
        .setCover(resourceID: "map")
        .build()
}
```

Each document has a stable ID and publication-relative path. The builder
updates navigation and resolves the illustration's path from the chapter.
Choose `.linear`, `.nonLinear`, or `.outsideReadingOrder` through a document's
reading-order setting when constructing documents directly. `EBOOK.Element`
and `EBOOK.Node` expose editable XML for full XHTML content.

## Import, revise, and export

```swift
import EBOOK
import Foundation

func convertNovel(source: URL, epub2: URL, epub3: URL, fb2: URL) throws {
    let imported = try EBOOK(contentsOf: source, as: .fb2())
    let revised = imported.editingMetadata {
        $0.title = "Field Notes, Revised"
        $0[.subject] = ["Travel", "Maps"]
    }

    try revised.epub(version: .epub2).write(to: epub2)
    try revised.write(to: epub3, as: .epub)
    try revised.write(to: fb2, as: .fb2(.zip))
}
```

Use `EBOOK(data:as:)` and `data(as:)` for in-memory conversion. For an
already-open native publication, use `EBOOK(epub:)` or `EBOOK(fb2:)`.
Use `editingChapter(id:_:)` to change an entire chapter and
`editingElement(id:in:_:)` to change a specific XML element. Use
`EBOOK.Builder(editing:)` to chain multiple changes, including adding
chapters and replacing illustrations.

## Choose the conversion path

EPUB export uses the editable document tree to generate package resources,
reading order, and navigation. FB2 export projects that tree into supported
FictionBook structures. XHTML structures and metadata undergo format-specific
mapping. Review formatting, navigation, and links in the exported book when
converting between formats. Edit an existing file through the native module
when you want to retain package-specific structures such as EPUB media
overlays or FB2 description groups.

## Assemble the publication model directly

Use the memberwise publication initializer when a CMS, importer, or
generator already supplies chapter markup and assets. Build the documents,
resource list, and navigation together. Navigation targets use URI syntax
relative to the publication root. A document references images and styles
relative to that document's path. Resource paths are unescaped archive paths.

```swift
import EBOOK
import Foundation

func assembleBook(png: Data, chapterXML: Data) throws -> EBOOK {
    let chapter = EBOOK.Document(
        id: "intro", title: "Introduction", path: "text/intro.xhtml",
        root: try EBOOK.Element.parse(chapterXML)
    )
    let map = EBOOK.Resource(
        id: "map", mediaType: .png,
        source: .file(path: "images/map.png", data: png)
    )
    return EBOOK(
        metadata: .init(title: "Field Notes", authors: ["Alex Rivera"], language: .english),
        documents: [chapter],
        resources: [map],
        navigation: [.init(title: chapter.title, target: chapter.path)],
        coverResourceID: map.id
    )
}
```

Pass a complete XHTML document in `chapterXML`. To show the same image in
the chapter, use `src="../images/map.png"` in its XHTML body. Use
`Document(id:title:path:language:readingOrder:content:)` when you have body
nodes and want the package to construct the XHTML root. `Element.parse(_:)`
and `data()` let you inspect or serialize the XML tree independently.

An `EBOOK` constructed from arrays can be edited before export. Keep IDs and
paths unique across documents and resources, and maintain navigation targets
if you change paths directly. The fluent operations check their inputs and
keep related references aligned for operations such as adding an illustration
or updating a chapter title.

## Author and revise without a builder

```swift
import EBOOK
import Foundation

func reviseBook(_ book: EBOOK, replacementMap: Data) throws -> EBOOK {
    try book
        .addingChapter(id: "appendix", title: "Appendix", readingOrder: .nonLinear, content: [
            .element(.init("p", text: "Additional route notes."))
        ])
        .editingChapter(id: "appendix") {
            $0.content.append(.element(.init("p", text: "Water is available at the river.")))
        }
        .replacingIllustration(id: "map", with: replacementMap)
        .settingCover(resourceID: "map")
        .editingMetadata { $0[.description] = ["An annotated route guide."] }
}
```

Start with an empty `EBOOK(metadata:)` to author using the same fluent API.
Use `settingCover(resourceID: nil)` to clear the cover. When opening an
EPUB 2 source, `convertedToEPUB3()` on the common model produces the EPUB 3
edition. For a multi-rootfile EPUB or a ZIP with multiple FB2 files, select
the entry through its native initializer first, then import the
selected publication into `EBOOK`.

## Inspect and convert an existing publication

Use `EBOOK(contentsOf:)` or `EBOOK(data:)` to identify a publication by its
XML root or ZIP directory. An EPUB container takes precedence over embedded
FB2 entries. For a ZIP containing several books, select an entry with
`FB2(contentsOf:archiveEntry:)` and pass the result to `EBOOK(fb2:)`.

For cataloging, `EBOOK.readMetadata(from:)` reads the EPUB package or parses
FB2 through its description. This skips validation of later FB2 content.
A compressed FB2 entry is still decompressed in full. `EBOOK.readCover(from:)`
returns local cover bytes and uses the native reader, including full FB2 validation.

```swift
let book = try EBOOK(contentsOf: input)
let text = book.plainText(includingSupplementary: true)
let moved = try book.movingChapter(id: "intro", to: "part1/intro.xhtml")
let result = try moved.convert(to: .fb2())
for warning in result.warnings { print(warning) }
try result.write(to: output)
```

By default, `plainText()` extracts only linear chapters, collapses whitespace,
and separates blocks with line breaks. It does not evaluate CSS.
Moving a chapter updates navigation and common XML URL attributes, including
relative image paths and inbound links. Review custom CSS syntax, scripts, and
documents with custom base URLs separately.

FB2 export keeps direct nested sections, grouping interleaved prose into
additional sections. Warnings cover unresolved links, image substitutions,
selected unsupported media, lists converted to text, and sections flattened
inside block containers. They describe export from the editable model.
Import losses and changes in styling are outside this report. EPUB export
uses its regular validation and returns an empty warning list.
