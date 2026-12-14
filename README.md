# swift-ebook

[![CI](https://github.com/tixster/swift-ebook/actions/workflows/ci.yml/badge.svg)](https://github.com/tixster/swift-ebook/actions/workflows/ci.yml)
[![License MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](LICENSE)
[![Swift 6.4](https://img.shields.io/badge/Swift-6.4-F05138?logo=swift&logoColor=white)](https://www.swift.org/)
[![Swift Package Index](https://img.shields.io/badge/Swift%20Package%20Index-swift--ebook-blue)](https://swiftpackageindex.com/tixster/swift-ebook)
[![Documentation](https://github.com/tixster/swift-ebook/actions/workflows/docs.yml/badge.svg)](https://tixster.github.io/swift-ebook/documentation/)
[![Platforms](https://img.shields.io/badge/Platforms-iOS%2015%2B%20%7C%20macOS%2012%2B%20%7C%20Mac%20Catalyst%2015%2B%20%7C%20tvOS%2015%2B%20%7C%20watchOS%209%2B%20%7C%20visionOS%201%2B%20%7C%20Linux-blue)](#installation)
[![SPM](https://img.shields.io/badge/SPM-compatible-brightgreen)](Package.swift)

Read, create, edit, and convert EPUB 2, EPUB 3, FictionBook 2, Markdown and CBZ books in Swift.
Use `EBOOK` to author a book once and export it in multiple formats. Use `EPUB`
or `FB2` directly to inspect or edit an existing publication with access to
its format-specific structures.

```swift
import EBOOK
import Foundation

let book = try EBOOK.Builder(title: "Field Notes", authors: ["Alex Rivera"], language: .english)
    .addChapter(id: "intro", title: "Introduction", content: [
        .element(.init("p", text: "The expedition starts here."))
    ])
    .build()

let revised = try book.editingChapter(id: "intro") { chapter in
    chapter.content.append(.element(.init("p", text: "Bring a map.")))
}

try revised.write(to: URL(fileURLWithPath: "field-notes.epub"), as: .epub)
try revised.write(to: URL(fileURLWithPath: "field-notes.fb2.zip"), as: .fb2(.zip))
```

## Capabilities

| Product | Use it for |
| --- | --- |
| [`EBOOK`](Sources/EBOOK/EBOOK.docc/EBOOK.md) | Share editable chapters, XML markup, illustrations, and publication metadata across formats. Export EPUB 2 or 3 and FB2 XML or ZIP. |
| [`EPUB`](Sources/EPUB/EPUB.docc/EPUB.md) | Inspect manifests, spine, navigation, XHTML, and cover art. Author and edit books with notes, structured content, page lists, landmarks, collections, fixed layouts, and EPUB 3 media overlays. |
| [`FB2`](Sources/FB2/FB2.docc/FB2.md) | Work with FB2 XML or ZIP archives, nested sections, notes, poetry, citations, tables, binary attachments, stylesheets, and FictionBook metadata. |
| [`EBOOKMarkdown`](Sources/EBOOKMarkdown/EBOOKMarkdown.docc/EBOOKMarkdown.md) | Parse, edit and serialize Markdown chapters. |
| [`CBZ`](Sources/CBZ/CBZ.docc/CBZ.md) | Read and write ordered raster pages. |
| [`EBOOKCore`](Sources/EBOOKCore/EBOOKCore.docc/EBOOKCore.md) | Use shared rich text, typed notes, metadata, media types, and link diagnostics. |

## Installation

Requires Swift 6.4. Apple deployment targets are macOS 12, iOS 15, watchOS 9,
tvOS 15, and visionOS 1. XML, HTML, and XPath use [swift-libxml2](https://github.com/tixster/swift-libxml2). On Debian or Ubuntu install `libxml2-dev` and `pkg-config`.
Apple SDKs include libxml2.

Add the dependency to your package manifest, then add the library product to
your target.

```swift
dependencies: [
    .package(url: "https://github.com/tixster/swift-ebook.git", from: "0.1.0"),
],
targets: [
    .executableTarget(name: "BookTool", dependencies: [
        .product(name: "EBOOK", package: "swift-ebook"),
    ]),
]
```

Add the products that match the imports in each example. Each of `EBOOK`,
`EPUB`, `FB2`, `EBOOKMarkdown` and `CBZ` re-exports `EBOOKCore`, so a single import gives you shared
types such as `BookChapter` and `RichText`. Use `EBOOKCore` directly when you
only need the shared types.
The optional `EPUBFontObfuscation` trait enables EPUB font obfuscation. See
[EPUB layout, audio, and fonts](Sources/EPUB/EPUB.docc/LayoutAudioAndFonts.md)
for setup and examples.

## Command line

Build with `swift build -c release --product ebook` or run from the checkout.
The CLI uses [Swift Argument Parser](https://github.com/apple/swift-argument-parser).
It refuses to overwrite existing files. The output extension selects the format.

```sh
swift run ebook --help
swift run ebook info book.epub
swift run ebook convert manuscript/ --to epub
swift run ebook convert manuscript/ --to fb2
swift run ebook convert manuscript/ --to fb2.zip
swift run ebook convert novel.fb2 -o chapters/
swift run ebook convert book.epub --to fb2.zip
swift run ebook convert book.epub --to md --split-chapters -o manuscript
swift run ebook convert comic.cbz -o illustrated.epub
swift run ebook validate book.epub
swift run ebook repair book.epub -o repaired.epub
swift run ebook optimize book.epub -o optimized.epub
swift run ebook typography book.md --language ru -o edited.md
swift run ebook search book.epub "Alice" --ignore-case
swift run ebook merge one.epub two.epub --title Collection -o collection.epub
swift run ebook split collection.epub --every 10 -o volumes
swift run ebook extract book.epub --from 2 --through 4 -o sample.epub
swift run ebook extract comic.cbz --images -o pages
swift run ebook diff book.md edited.md
```

Chapter numbers in the CLI are one-based and inclusive. Validation errors
produce exit status 1. Repair reports remaining issues and can also return 1.
Both commands require a readable publication. Use the native recovery readers
for damaged EPUB and FB2 containers.

## Examples by capability

### Convert between supported publications

The source and destination can each be EPUB, FB2, FB2 ZIP, Markdown,
a Markdown directory or CBZ. The editable Swift model is `EBOOK`.
The destination file extension selects the format. Use a directory URL
for a new folder of chapters with shared images. Existing output is protected.

```swift
import EBOOK
import Foundation

let folder = URL(fileURLWithPath: "manuscript", isDirectory: true)
let warnings = try EBOOK.convert(from: folder, to: URL(fileURLWithPath: "book.epub"))
let book = try EBOOK(contentsOf: folder)
try book.export(to: URL(fileURLWithPath: "book.fb2"))
try book.export(to: URL(fileURLWithPath: "book.fb2.zip"))
try book.export(to: URL(fileURLWithPath: "draft", isDirectory: true))
```

With no `metadata.json`, the folder name becomes the book title. Markdown files are read in numeric
filename order. A link to another Markdown file targets its first chapter.
For files and folders, referenced images under `images/` are loaded on demand.
Nested paths and percent-encoded names are supported. Symlinks and paths
outside that folder are rejected. Missing files cause an error. External
images stay remote and may be omitted by formats that require embedded data.
Use `EBOOK(markdownDirectory:language:images:limits:)` to supply a language and
override image references with your own bytes.

### Build and edit Markdown chapters

```swift
import EBOOK
import EBOOKMarkdown
import Foundation

let draft = try EBOOKMarkdown.Builder(title: "Field Notes", authors: ["Ada"], language: .english)
    .addChapter(id: "intro", title: "Introduction", markdown: "A **new** route.")
    .addChapter(title: "Journal") {
        BookBlock.heading("Morning", level: 2)
        BookBlock.paragraph("Clear skies.")
    }
    .build()

let revised = try draft.addingChapter(title: "End", blocks: [.paragraph("Home.")])
try revised.export(to: URL(fileURLWithPath: "notes.epub"))
try revised.export(to: URL(fileURLWithPath: "notes.fb2"))
print(revised.markdown())
```

Import the native module and `EBOOK` to use `EbookConvertible` on EPUB,
FB2, EBOOKMarkdown and CBZ. Call `ebook()`, `epub()`, `fb2()` or `cbz()`
for model values. Use `try epub.markdown()` to obtain an `EBOOKMarkdown`
value. On an editable `EBOOK`, `ebookMarkdown()` returns the model and
`markdown()` returns a string. Use `convert(to:)` for
serialized bytes with warnings and `export(to:)` for a file or directory.
Conversion rebuilds the publication and may lose native layout or metadata.
Plain Markdown preserves content, while authoring metadata and cover
assignments stay in memory for conversion to EPUB and FB2.

The text builders accept shared `BookChapter` values. CBZ accepts image-only
chapters or individual pages through `CBZ.Builder().addPage(data:)` and
`addingPage(data:)`. Its first page is the cover. A CBZ archive has no
editable prose. Exporting a book without raster illustrations to CBZ fails.

### Export an EPUB as a Markdown directory

```swift
import EBOOK
import Foundation

let book = try EBOOK(contentsOf: URL(fileURLWithPath: "book.epub"))
try book.writeMarkdownDirectory(to: URL(fileURLWithPath: "manuscript", isDirectory: true))
```

The equivalent CLI command is `swift run ebook convert book.epub --to md --split-chapters -o manuscript`.
Without `-o`, the directory defaults to `book-markdown`. The destination must be new.

```text
manuscript/
  metadata.json
  chapter-001.md
  chapter-002.md
  images/
    cover.jpg
    image-001.png
    image-002.jpg
```

The versioned `metadata.json` stores all Dublin Core fields, contributors
and roles, series, additional entries, vocabularies, page progression and
cover attributes. Its optional `cover` path points to the original image
bytes under `images/cover.<extension>`. The cover is written even when no
chapter references it. Both `EBOOK(contentsOf:)` and `EBOOKMarkdown(directory:)`
read this file automatically. An explicit import language overrides the
primary language. Export to a single Markdown file omits the JSON.

By default, both Markdown outputs group consecutive documents by the table of
contents. Illustrations and text continuations stay with their chapter. A new
leading H1, a navigation page or a fixed-layout page also starts a section.
Without usable navigation, each linear document stays separate. Referenced
supplementary notes are appended with their return links.

Use `book.chapterGroups()` to inspect the groups. The same strategy works
with `try epub.markdown(splitting: .readingOrder)` and
`try epub.writeMarkdownDirectory(to: directory, splitting: .tableOfContents)`.

| Swift strategy | CLI `--chapter-splitting` | Chapter boundaries |
| --- | --- | --- |
| `.automatic` | `automatic` | Navigation and independent sections (default) |
| `.readingOrder` | `reading-order` | One per linear document |
| `.tableOfContents` | `table-of-contents` | Documents targeted by the table of contents |

Each group becomes one numbered file or one H1 in the combined file.
A document is never split at internal anchors. Links use relative filenames
and explicit anchors, or just anchors in a single file. A missing fragment
in an exported document falls back to the start of that document.

Image links
such as `![Map](<images/image-001.png>)` stay relative to that file. Local and
inline images with identical bytes share a file. Remote URLs stay external.
A missing local image stops export before publishing the directory. Omit
`--split-chapters` for a single Markdown file with embedded images.

### Markdown and comic archives

```swift
import EBOOK
import Foundation

let mapBytes = try Data(contentsOf: URL(fileURLWithPath: "map.png"))
let source = "# Intro\n\nA **short** chapter.\n\n![Map](map.png)"
let book = try EBOOK(markdown: source, language: "en", images: ["map.png": mapBytes])
try book.write(to: URL(fileURLWithPath: "chapter.md"), as: .markdown)
let manuscript = try EBOOK(markdownDirectory: URL(fileURLWithPath: "drafts"))
let comic = try EBOOK(contentsOf: URL(fileURLWithPath: "issue.cbz"))
let pages = try comic.data(as: .cbz)
```

Markdown files use the `.md` or `.markdown` extension. Pass `as: .markdown`
for in-memory data. H1 headings start chapters. Directory import reads
visible files in numeric order without descending into subdirectories.
String and data input accept embedded image URLs or an explicit image
dictionary. File and directory input also resolve local paths under `images/`. Export embeds local images and flattens unsupported styling.
The parser uses [swift-markdown](https://github.com/swiftlang/swift-markdown).

CBZ import creates a chapter per raster page and uses the first page as
the cover. Export retains only referenced raster illustrations in reading
order, including repeats. It discards prose, styling and archive metadata.
Reader and inspection APIs materialize Markdown and CBZ via the EPUB model.
Use the standalone modules to avoid that conversion.

### Edit, check and compare editions

```swift
let selection = try book.extract(chapters: 0..<1)
let volumes = try book.splitting(by: .chapterCount(10))
let combined = try EBOOK.merging(volumes)
let edited = book.typography(language: .russian).repair(options: .safe)
for issue in edited.validate().issues {
    print(issue.severity, issue.code, issue.documentID ?? "-", issue.message)
}
let changes = try book.diff(from: edited)
let updated = try book.applying(changes)
```

The Swift range is zero-based and half-open. Extraction keeps linked
supplementary documents and prunes unused assets. Typography handles Russian
and English quotes, dashes, ellipses, spaces and selected nonbreaking spaces.
It operates on prose text nodes and skips code. Validation checks identifiers,
paths, links, notes, headings, alt text, missing metadata, empty chapters
and repeated content. Safe repair fills missing labels, language and navigation.
It leaves ambiguous content intact. Diff matches chapters by ID and compares
plain-text lines. It retains both editions in memory and rejects a different base.

### Save annotations and restore a quotation

```swift
if let chapter = book.chapters.first,
   let hit = try book.search("short", in: chapter.id).first {
    let range = try chapter.textRange(hit.range)
    let notes = BookAnnotations(publicationID: "edition-1",
        bookmarks: [.init(locator: hit.locator, title: "Return here")],
        highlights: [.init(range: range, color: .yellow, comment: "Review")])
    let json = try JSONEncoder().encode(notes)
    let saved = try JSONDecoder().decode(BookAnnotations.self, from: json)
    let restored = edited.chapters.first?.restoring(saved.highlights[0].range)
    print(restored?.start.textOffset as Any)
}
```

Store annotations separately with an edition identifier. Capture a range on
the document to retain context. Restoration looks for the exact quotation
in the supplied chapter and returns nil on tied matches. EPUB readers expose
`epubCFI(for:)` and `locator(epubCFI:)` for numeric text points. CFI ranges,
assertions, media offsets and synthetic text are outside this subset.


### Detect, read, and convert a book

```swift
import EBOOK
import Foundation

let input = URL(fileURLWithPath: "novel.epub")
let info = try EBOOK.inspect(input)
print(info.format, info.title ?? "", info.chapterCount ?? 0)
let cover = info.cover

let book = try EBOOK(contentsOf: input)
let text = book.plainText()
let result = try book.convert(to: .fb2(.zip))
for warning in result.warnings { print(warning) }
try result.write(to: URL(fileURLWithPath: "novel.fb2.zip"))
```

Call `EBOOK.inspect(input, including: [.metadata, .chapterCount])` to skip
cover extraction. Inspection uses one native reader and accepts a URL or Data.
For a partial FB2 parse, `EBOOK.readMetadata(from: input)` stops after the description. Opening a book for editing loads the full model.
See [authoring and conversion](Sources/EBOOK/EBOOK.docc/AuthoringAndConversion.md)
for link rewriting and the scope of conversion warnings.

### Extract illustrations and other resources

The same API works on `EBOOK`, `EPUB`, and `FB2`. Use a native reader to avoid
importing an entire publication into the editable model.

```swift
import EPUB
import Foundation

let book = try EPUB(contentsOf: URL(fileURLWithPath: "novel.epub"))
let images = try book.resources(matching: .images)
let firstImage = try images.first?.data()
let fonts = try book.extractResources(.fonts)
let pngs = try book.extractResources(.mediaType(.png))
let files = try book.extractResources(.illustrations, to: URL(fileURLWithPath: "art"))
```

`.images` lists all local images. `.illustrations` follows reading order and
returns each linked image once, including a cover if used in the content.
It follows XHTML images, SVG image links, `srcset` candidates, common CSS
`url()` references, image data URLs and FB2 body images, including notes.
Stylesheets are scanned as UTF-8 without evaluating selectors. Remote data
is never downloaded. Inline data URLs appear in linked selections only.
Use `.cover` for explicitly declared covers. Other filters include `.audio`,
`.video`, `.stylesheets`, `.scripts`, `.documents`, and `.all`.

The directory overload writes one file at a time as `0001.png`, `0002.jpg`,
and so on. Unknown types use `.bin`. Existing files cause an error and
previously written files remain in place.

### Read chapters on demand

```swift
import EBOOK
import Foundation

func read(_ input: URL) async throws {
    let reader = try EBOOK.Reader(contentsOf: input, options: .init(
        limits: .init(maximumEntries: 10_000, maximumResourceBytes: 128 << 20,
                      maximumTotalBytes: 512 << 20),
        cacheBytes: 8 << 20
    ))
    for try await chapter in reader.chapters {
        print(chapter.title, chapter.plainText())
    }
    for item in try reader.resources(matching: .images) {
        print(item.id, try item.imageInfo() as Any)
    }
    reader.clearCache()
}
```

The reader projects linear local XHTML, SVG and DTBook spine documents or
top-level sections of the first FB2 body. FB2 retains the XML tree and validates
Base64 in chunks. FB2 ZIP input decompresses the complete XML entry. The cache
budget covers retained resource bytes only. Defaults disable caching and impose
no additional input limits. To stream a native attachment to disk, call
`try item.write(to: newFile)`. Protected EPUB fonts require a full decode.

### Navigate and search without importing the editable model

```swift
import EBOOK
import Foundation

func findPassage(in input: URL) async throws {
    let reader = try EBOOK.Reader(contentsOf: input)
    let contents = try reader.tableOfContents()
    if let start = contents.first?.locator {
        let position = try reader.resolve(start)
        print(position.chapter.title, position.textOffset)
        let next = try reader.nextChapter(after: start.chapterID)
        print(next?.title ?? "")
    }
    for try await hit in reader.search("river", options: [.caseInsensitive], limit: 10) {
        let bookmark = try JSONEncoder().encode(hit.locator)
        print(hit.context, bookmark.count, try reader.progress(at: hit.locator))
    }
}
```

Use `reader.chapters.ids` and `reader.chapter(id:)` for direct access.
Contents entries can lack a locator, including nested FB2 sections without IDs
and EPUB links outside the primary reading order. Store a `BookLocator` with
the book edition. Its UTF-16 offset is relative to the start of the chapter
or the first text at its fragment. Resolution returns an absolute offset in
the chapter’s `plainText()`. Progress weights each chapter equally.

Search buffers matches from one primary chapter at a time and checks cancellation
between chapters and results. The limit caps returned matches. Supplementary
documents require the editable model.

### Follow links and display a chapter

```swift
import EBOOK

func display(_ reader: EBOOK.Reader, chapterID: String, href: String, isNote: Bool) throws {
    if isNote {
        let note = try reader.resolveNote(href, from: chapterID)
        print(note.note.blocks.map(\.plainText))
    } else if let target = try reader.resolveLink(href, from: chapterID) {
        let position = try reader.resolve(target)
        print(position.chapter.title, position.textOffset)
    }
    let html = try reader.chapterHTML(id: chapterID)
    print(html.utf8.count)
}
```

`resolveLink` returns nil for external links and destinations outside the primary
reading order. Use `resolveNote` for note references, including supplementary
documents. For a short excerpt use `reader.preview(maxCharacters: 250)`.
For text-weighted progress, `reader.textProgress(at:)` reads all primary chapters.

`chapterHTML` outputs XHTML for EPUB HTML/XHTML chapters and FB2 sections.
It embeds directly referenced local images by default. Pass a `resourceURL`
closure to supply application URLs for local assets instead. Scripts and remote
links can remain in the markup. Treat the result as untrusted when displaying it.

Run the optional benchmark with a local book:

```sh
EBOOK_BENCHMARK=/path/to/book.epub swift test -c release --filter benchmarkBookReader
```

### Inspect links and query markup

```swift
let chapterArt = try book.resources(matching: .illustrations, in: "intro")
let uses = try book.usages(of: "map")
let duplicates = book.duplicateResources()
let unused = book.unusedResources()
let updated = try book.removingResource(id: "old-map", redirectingTo: "map")
let sources = try book.xpath("//xhtml:img[@alt='Map']/@src", in: "intro")
```

Use the editable `EBOOK` model for resource analysis and replacement.
`unusedResources()` reports local assets with no recognized direct static links.
Review results for scripted books, custom metadata, and non-UTF-8 stylesheets.
Removal refuses known references unless they can be redirected to a local
resource of the same declared type.

```swift
let titles = try epub.xpath("//dc:title/text()")      // OPF
let images = try epub.xpath("//xhtml:img/@src", in: "intro")
let notes = try fb2.xpath("//fb:body[@name='notes']//fb:section/@id")
let title = try epub.xpathString("normalize-space(//dc:title)")
let hasCover = try fb2.xpathBool("boolean(//fb:coverpage)")
let paragraphs = try fb2.xpathNumber(
    "count(.//fb:p)", relativeTo: "//fb:section[@id=$id]", variables: ["id": "chapter-1"]
)
```

See [XPath support](Sources/EBOOKCore/EBOOKCore.docc/PublicationQueries.md)
for syntax, namespace aliases, and limitations.

### Search, analyze, and optimize

```swift
let matches = try book.search("river", options: [.wholeWords, .caseInsensitive])
let edited = try book.replacingText("river", with: "stream", in: "intro")
print(edited.statistics.wordCount, edited.statistics.estimatedReadingTime)
let result = try edited.optimized(options: [.deduplicateResources, .normalizePaths])
print(result.report.savedBytes, result.report.blockers)
```

Use `chapter.blocks` for structured content and `BookBlockBuilder` for
declarative authoring. See [search, typed markup, and optimization](Sources/EBOOK/EBOOK.docc/SearchBlocksAndOptimization.md)
for examples, offset semantics, and the scope of each optimization pass.

### Open, inspect, and diagnose books

```swift
import EPUB
import FB2
import Foundation

let epub = try EPUB(contentsOf: URL(fileURLWithPath: "input.epub"),
                    mode: .recovery, linkValidation: .onOpen)
print(epub.metadata.title ?? "", try epub.tableOfContents(), epub.linkDiagnostics())
for item in epub.xhtmlReadingOrder {
    print(try epub.xhtml(resourceID: item.resourceID).blocks.map(\.plainText))
}
let coverBytes = try epub.coverImage.map { try epub.resourceData(id: $0.id) }

let fb2 = try FB2(contentsOf: URL(fileURLWithPath: "input.fb2.zip"), mode: .recovery)
print(fb2.description?.titleInfo?.title?.value ?? "", fb2.linkDiagnostics)
print(fb2.textBodies.flatMap(\.sections).flatMap(\.paragraphs).map(\.plainText))
```

Both readers also take `Data`. EPUB can select an OPF rootfile with
`packagePath:`; FB2 can select a file from a ZIP with `archiveEntry:`.

### Manage chapters

```swift
import EBOOK

func revise(_ book: EBOOK) throws -> EBOOK {
    try book.removingChapter(id: "preface")
        .reorderingChapter(id: "intro", to: 0)
        .renamingChapter(id: "intro", title: "Introduction")
        .mergingChapters(ids: ["part-1", "part-2"])
}
```

Indices count primary chapters from zero. Reordering sorts sibling navigation
entries and leaves supplementary slots in place. Removal preserves resources
and refuses the last chapter or a chapter with known incoming document or CSS
links. Merging keeps the first chapter’s ID, title, and path. It rebases static
links and rejects duplicate anchors, script elements, and custom base URLs
in the selected XHTML chapters. Styles from joined chapters can affect the
whole merged document.

### Create a book directly and convert it

```swift
import EBOOK
import Foundation

let chapter = EBOOK.Document(id: "intro", title: "Introduction", content: [
    .element(.init("p", text: "Follow the ridge.", attributes: ["id": "route"]))
])
let book = EBOOK(
    metadata: .init(title: "Field Notes", authors: ["Alex Rivera"], language: .english),
    documents: [chapter],
    navigation: [.init(title: chapter.title, target: chapter.path)]
)
let edited = try book.editingElement(id: "route", in: "intro") {
    $0.children = [.text("Follow the ridge to the river.")]
}
let epub2 = try edited.epub(version: .epub2).data()
let epub3 = try edited.data(as: .epub)
let fb2XML = try edited.data(as: .fb2(.xml))
let fb2ZIP = try edited.data(as: .fb2(.zip))
let imported = try EBOOK(data: fb2ZIP, as: .fb2())
```

### Parse plain text with notes

```swift
import EBOOKCore

let inline = try RichText.parse("Cross the [ford]{A shallow river crossing.} here.^[Check water levels.]")
let blocks = try BookBlock.parse("""
    Follow the [ridge][^route].

    Return the same way.[^route]

    [^route]: See the northern route on the map.
    """)
```

Use a label in brackets to make the words themselves the link. Without a label,
the writer supplies a number. Labeled links do not consume numbers by default.
Blank lines separate paragraphs in `BookBlock.parse`. Indent a definition's
continuation by four spaces. Note text accepts `**bold**` and `*italic*`.

```swift
let glossary = NoteGlossary(["route": "See the northern route."], kind: .endnote)
var parser = NoteParser(glossary: glossary, scope: .book, style: .superscript)
let first = try parser.parseChapter("Take the [ridge][^route].^[Check the weather.]")
let second = try parser.parseChapter("Return the same way.[^route]")
```

Use one parser for the book, or set `scope: .chapter` to restart numbering.
Set `SWIFT_EBOOK_NOTE_SAMPLES` to an existing directory when running
`swift test --filter mixedNotesInTwoChapters` to write `Notes.epub` and `Notes.fb2`.

See [Rich text and notes](Sources/EBOOKCore/EBOOKCore.docc/RichTextAndNotes.md)
for escaping and definition rules.

### Create EPUB chapters with formatting, notes, lists, and tables

```swift
import EPUB

let note = Note(id: "survey", blocks: [.init(content: [.text("Survey, 1924.")])])
let chapter = EPUB.XHTMLContentDocument(id: "route", title: "The route", contentBlocks: [
    .text(.init(content: [.bold([.text("Keep left.")]), note.reference()])),
    .list(.init(.unordered, items: [.init(content: [.inline([.text("Map")])])])),
    .table(.init(rows: [.init(cells: [.init(content: [.inline([.text("North")])])])]))
], includeTitleHeading: true)
let epub = try EPUB(version: .epub3, title: "Field Notes", language: .english,
                    contentDocuments: [chapter])
```

### Share chapter arrays across native formats

```swift
import EBOOK
import EPUB
import FB2
import Foundation

func makeEditions(map: Data) throws -> (EBOOK, EPUB, FB2) {
    let chapters = [
        BookChapter(title: "Introduction", blocks: [
            .paragraph("Follow the ridge."),
            .image(data: map, attributes: ["alt": "Trail map", "class": "wide"])
        ])
    ]
    let book = try EBOOK(metadata: .init(title: "Guide", language: "en"), chapters: chapters)
    let epub = try EPUB(title: "Guide", language: "en", chapters: chapters)
    let fb2 = try FB2(title: "Guide", language: "en", authors: [.init(nickname: "Alex")], chapters: chapters)
    return (book, epub, fb2)
}
```

All three types accept `addingChapter(_:)` and `addingChapter(id:title:blocks:)`.
They return a new value. The native methods edit the selected EPUB package
or FictionBook XML directly. Each builder also accepts `addChapter(_:)` and
`addChapter(id:title:blocks:)`. Use `addingIllustration(data:to:)` to append
an image to an existing chapter.

Omit the chapter ID to allocate the first free `chapter-1`, `chapter-2`, and so on.
A `BookChapter` input has an optional `id`. Read the assigned ID from the resulting
book. Explicit chapter IDs in an array are reserved before automatic IDs.

Chapters built from blocks start with an `<h1>` containing the chapter title.
An existing first heading keeps its text and level. Pass `includeTitleHeading: false`
to skip the generated heading while keeping the EPUB table of contents entry.
Complete XHTML documents keep their original headings.

FB2 uses the first heading as the section title, or generates one from the
chapter title by default. With `includeTitleHeading: false` and no leading heading,
the section has no title and may be absent from the reader's table of contents.

### Publish an illustrated novel

```swift
import EBOOK
import EPUB
import Foundation

func novel(cover: Data, plates: [Data]) throws -> EPUB {
    let book = try EBOOK.Builder(title: "旅", authors: ["Alex"], language: "ja")
        .setReadingDirection(.rightToLeft)
        .applyTheme(.lightNovel)
        .setCover(data: cover)
        .addTitlePage(cover: cover, illustrator: "Yuki")
        .addIllustrations(title: "挿絵", images: plates, layout: .onePerPage)
        .addChapter(id: "first", title: "第一章", blocks: [
            .paragraph([.ruby("旅", reading: "たび")]).writingMode(.verticalRL)
        ])
        .addCredits(title: "制作", entries: [("イラスト", "Yuki")])
        .build()
    return try book.epub(profile: .appleBooks(startPage: .chapter("first")))
}
```

Use `.leftToRight` or `.rightToLeft` for EPUB 3 page turns. This setting keeps
the input order of chapters and illustrations. Text direction and vertical
writing are separate controls. See the [publishing guide](Sources/EBOOK/EBOOK.docc/Publishing.md)
for reader profiles, samples, volumes, spread splitting and font subsetting.

### Export one EPUB for several readers

```swift
import EBOOK
import EPUB

func prepareEdition(_ book: EBOOK) throws -> EPUB {
    let profiles: [EBOOK.EPUBProfile] = [
        .appleBooks(startPage: .chapter("first")), .kindle, .kobo, .googlePlayBooks
    ]
    for issue in try book.validate(for: profiles) { print(issue) }
    return try book.epub(profiles: profiles)
}
```

Use `try book.epub(profile: .universal)` to select all four stores with their
default settings. Add Apple Books options with
`try book.epub(profiles: [.universal, .appleBooks(scrollAxis: .vertical)])`.

### Customize filenames and block attributes

```swift
import EPUB

let layout = EPUB.PathLayout(
    chapters: "Text", images: "Images", stylesheets: "Styles",
    fonts: "Fonts", attachments: "Resources", naming: .slug
)
let edition = try EPUB.Builder(title: "Trail Guide", language: .english, pathLayout: layout)
    .addStylesheet(css: ".lead { font-weight: bold; }")
    .addChapter(title: "First Day", blocks: [
        .heading("First Day").attributes(["id": "day-one"]),
        .paragraph("Start early.", attributes: ["class": "lead"]).style("color: teal"),
        .quote([.paragraph("Follow the ridge.")]).attributes(["lang": "en"])
    ])
    .build()
```

The first chapter is stored as `Text/first-day.xhtml`. The chapter ID remains
`chapter-1`. The same layout works with `EBOOK`, `EBOOK.Builder`, and the
`EPUB` and `EBOOK` chapter-array initializers. Set `book.pathLayout` after
opening an existing publication to configure future additions. Explicit paths
and existing files are preserved. The layout is not serialized as metadata.

Use decoded directories relative to the package. An empty string selects its
root. Configure `audio` and `video` separately. The default `.sequential`
keeps the original filenames. Use `.slug` for titles and asset labels,
`.uuid` for random names, or `.contentHash` for a stable FNV-1a fingerprint
of the generated chapter markup or asset bytes at insertion. Hashes are
for naming only. Later edits keep the path. Collisions receive numeric suffixes.

Use `.attributes(_:)` on blocks to add XHTML attributes and `.style(_:)` to
set inline CSS. Generated URLs and structural attributes take priority.
FB2 supports a subset, including paragraph IDs, language and style.
Clients with exhaustive switches over `BookBlock` should handle the new
`.attributed` case.

### Reuse CSS and style individual words

```swift
import EPUB

let bodyStyle = BookStyle()
    .fontFamily("Georgia").fontSize(.em(1)).lineHeight(1.5)
    .textAlignment(.justify).textIndent(.em(1.5))
let sheet = BookStylesheet()
    .rule(.body, style: bodyStyle)
    .rule(.class("lead"), style: BookStyle().textIndent(.px(0)))

let guide = try EPUB.Builder(title: "Trail Guide", language: .english)
    .addStylesheet(sheet)
    .addChapter(title: "First day", blocks: [
        .heading("First day").pageBreakBefore(.always).pageBreakAfter(.avoid),
        .paragraph([.text("Bring "), .text("water").bold().foregroundColor(.red)])
            .id("start").class("lead").widows(2).orphans(2),
        .section(blocks: [.paragraph("Trail notes")])
            .epubType(.part).role(.docPart).ariaLabel("Trail notes")
    ])
    .build()
```

Use `.style(bodyStyle)` to merge a reusable style into inline declarations.
Later modifiers override matching properties. A raw string passed to
`.style("color: teal")` replaces the entire inline style. Use `.removeStyle(.fontSize)`,
`.removeClass("lead")` or `.removeAttribute("title")` to remove individual values.

For EPUB and EBOOK, `try guide.extractingRepeatedStyles(minimumOccurrences: 3)`
moves matching inline declarations to a shared stylesheet. EBOOK also offers
`optimized(options: [.extractRepeatedStyles])` with a default threshold of two.
This is opt-in because class rules have lower specificity than inline CSS.
Review the result with any existing stylesheets. Declarations containing
URL references stay inline.

### Add complete XHTML documents

```swift
let page = try EPUB.XHTMLDocument(data: xhtmlData)
let epub = try EPUB(title: "Guide", language: "en", xhtmlDocuments: [page])
let updated = try epub.addingChapter(title: "Arrival", blocks: [.paragraph("Camp here.")])
```

`EPUB.Builder.addChapter(page)`, `epub.addingChapter(page)` and
`editor.insertXHTML(document: page)` generate the file path and update the
manifest, reading order and table of contents. The label comes from the
XHTML title, the first nonempty heading or the chapter number. Pass
`navigationLabel:` to override it. The original XHTML links are preserved,
so supply any referenced files separately.

### Add resources without a builder

```swift
import EBOOK
import Foundation

func fieldGuide(cover: Data, maps: [Data], font: Data) throws -> EBOOK {
    var blocks: [BookBlock] = [
        .paragraph([.text("Follow the ridge."), .footnote("Check the trail markers.")])
    ]
    for map in maps {
        blocks.append(.image(data: map, alternativeText: "Trail map",
                             attributes: ["class": "map", "width": "640"]))
    }

    return try EBOOK(metadata: .init(title: "Field Notes", language: "en"))
        .settingCover(data: cover, attributes: ["class": "cover", "alt": "The ridge"])
        .addingFont(data: font, family: "Guide")
        .addingStylesheet("body { font-family: Guide } .map { max-width: 100% }")
        .addingChapter(id: "route", title: "The route", path: "text/route.xhtml", blocks: blocks)
}
```

You can also create a standalone `try EBOOK.Document(id: "route", title: "Route", blocks: blocks)`
and pass it to `book.addingChapter(_:)`. Both `blocks:` and `content:` arrays accept
`.image(data:)`, `.audio(data:)`, `.video(data:)` and `.attachment(data:label:)`.
See [authoring and conversion](Sources/EBOOK/EBOOK.docc/AuthoringAndConversion.md)
for detection, file reuse, format differences and the matching builder methods.

### Add publication metadata, a cover, and an illustration

```swift
import EBOOK
import Foundation

func illustratedBook(png: Data) throws -> EBOOK {
    try EBOOK.Builder(title: "Field Notes", authors: ["Alex Rivera"], language: .english)
        .addChapter(id: "route", title: "The route")
        .addIllustration(id: "map", data: png, mediaType: .png, path: "images/map.png",
                         to: "route", alternativeText: "Map of the ridge")
        .setCover(resourceID: "map")
        .editMetadata { $0[.subject] = ["Maps", "Travel"] }
        .build()
}
```

### Add EPUB navigation and group resources

```swift
import EPUB

let chapter = EPUB.XHTMLContentDocument(id: "route", title: "The route", blocks: [
    .init(content: [.text("Follow the ridge.")], attributes: ["id": "ridge"])
])
let target = chapter.href + "#ridge"
let epub = try EPUB(
    version: .epub3, title: "Field Notes", language: .english,
    contentDocuments: [chapter],
    pageList: .init(pages: [.init(label: "1", href: target)]),
    landmarks: .init(entries: [.init(label: "Start reading", href: target, roles: [.bodyMatter])]),
    contributors: [.init(name: "Robin Lee", roles: [.illustrator])],
    collections: [.init(name: "Expedition journals", position: "1")],
    packageCollections: [.init(roles: ["https://example.org/roles#maps"], links: [.init(href: chapter.href)])]
)
```

### Typed publication metadata

EPUB, FictionBook, and EBOOK use the same language and identifier types. Use
`.english` for `en`, or `.init(rawValue: "zh-Hant-TW")` for any BCP 47 tag,
including script, region, variant, or private-use subtags. Tags are preserved verbatim.

Use `.uuid(UUID())`, `.isbn("9780306406157")`, `.issn("1046-8188")`,
`.doi("10.1000/182")`, `.urn(namespace: "example", value: "atlas")`, or
`.custom("publisher-id")`. EPUB can record an additional ISBN or ISSN with
`.identifier(.isbn("9780306406157"))` in `additionalMetadata`. For FB2,
`identifier` writes `document-info/id`. Set `PublishInfo.isbn` to record
the bibliographic ISBN in `publish-info/isbn`.

### Package prepared EPUB files and configure fixed layout

```swift
import EPUB
import Foundation

func packageAtlas(page: Data, navigation: Data) throws -> EPUB {
    try EPUB(
        version: .epub3, title: "Atlas", language: .english, identifier: .urn(namespace: "example", value: "atlas"),
        assets: [
            .init(id: "map", mediaType: .xhtml, source: .file(path: "map.xhtml", data: page)),
            .init(id: "nav", mediaType: .xhtml, source: .file(path: "nav.xhtml", data: navigation))
        ],
        readingOrder: [.init(resourceID: "map")], navigationID: "nav",
        rendition: .init(layout: .prePaginated)
    )
}

let fallback = EPUB.Asset(
    id: "map-data", mediaType: .xml,
    source: .file(path: "map.xml", data: Data("<map xmlns=\"https://example.org/map\"/>".utf8)),
    fallbackID: "map", requiredNamespace: "https://example.org/map"
)
```

The map XHTML declares a viewport. The navigation XHTML contains an EPUB
table of contents that links to `map.xhtml`. The separate fallback asset
illustrates EPUB 2 custom XML. Use it in an EPUB 2 package that has the
`map` XHTML resource and an NCX table of contents.

### Synchronize narration and embed fonts in EPUB

```swift
import EPUB
import Foundation

func addMedia(to builder: EPUB.Builder, narration: Data, font: Data) {
    builder.addAsset(.init(id: "voice", mediaType: .mp3,
                           source: .file(path: "voice.mp3", data: narration)))
    builder.mediaOverlays = [.init(id: "sync", path: "sync.smil", nodes: [
        .sequence(.init(text: .init(resourceID: "route"), nodes: [
            .segment(.init(text: .init(resourceID: "route", fragment: "ridge"),
                           audio: .init(resourceID: "voice", clipBegin: 0, clipEnd: 2)))
        ]))
    ])]
    builder.addAsset(.init(id: "font", mediaType: .trueType,
                           source: .file(path: "reading.ttf", data: font), obfuscateFont: true))
    builder.addAsset(.init(id: "css", mediaType: .css, source: .file(
        path: "book.css", data: Data("@font-face { font-family: Reading; src: url(reading.ttf); } body { font-family: Reading; }".utf8)
    ))).addStylesheet("book.css")
}
```

Use an EPUB 3 builder with a `route` chapter containing `id="ridge"`, and
supply real MP3 and TTF data. Enable `EPUBFontObfuscation` for the font
asset above. See [layout, media overlays, and fonts](Sources/EPUB/EPUB.docc/LayoutAudioAndFonts.md).

### Create FB2 with nested sections, poetry, citations, and tables

```swift
import FB2

let poem = FB2.Poem(parts: [.stanza(.init(verses: [.init(content: [.text("Across the ridge")])]))])
let citation = FB2.Citation(blocks: [.paragraph(.init(content: [.text("From the journal.")]))])
let table = FB2.Table(rows: [.init(cells: [.init(.header, text: .init(content: [.text("Waypoint")]))])])
let chapter = FB2.Section(id: "route", title: "The route", blocks: [
    .paragraph("The expedition starts here."), .poem(poem), .citation(citation), .table(table)
])
let fb2 = try FB2(
    title: "Field Notes", language: .english, authors: [.init(nickname: "Alex Rivera")],
    sections: [.init(title: "Expedition", content: .sections([chapter]))]
)
let zip = try fb2.data(container: .zip)
```

### Add FB2-native metadata, images, stylesheets, and attachments

```swift
import FB2
import Foundation

func makeFB2(png: Data) throws -> FB2 {
    try FB2.Builder(title: "Field Notes", language: .english, authors: [.init(nickname: "Alex Rivera")])
        .editMetadata { $0.titleInfo?.keywords = .init("maps, travel") }
        .addAttachment(.init(id: "map", mediaType: .png, data: png))
        .addSection(id: "route", title: "The route", blocks: [
            .imageReference(.init(href: "#map", alternativeText: "Map")),
            .paragraph("Follow the ridge.")
        ])
        .setCover(.init(data: png, mediaType: .png))
        .addStylesheet(.css("p { text-indent: 1em; }"))
        .build()
}
```

### Edit an existing EPUB or FB2 in its native format

```swift
import EPUB
import FB2

func revise(epub: EPUB, fb2: FB2) throws -> (EPUB, FB2) {
    let revisedEPUB = try epub.edit {
        try $0.setTitle("Field Notes, Revised")
            .insertContentDocument(.init(id: "preface", title: "Preface", blocks: [
                .init(content: [.text("A new introduction.")])
            ]), at: 0)
    }
    let revisedFB2 = try fb2.edit {
        try $0.setTitle("Field Notes, Revised")
            .insertSection(.init(id: "preface", title: "Preface", blocks: [
                .paragraph("A new introduction.")
            ]), at: 0)
    }
    return (revisedEPUB, revisedFB2)
}
```

Native edit transactions also support moving, replacing, and removing
content. Apply related changes together so the editor validates links
against the final structure.

## Documentation and tests

Open the package in Xcode and choose **Product → Build Documentation** to browse
the guides and API reference.

Run the tests in both trait configurations.

```sh
swift test
swift test --traits EPUBFontObfuscation
```

## License

Distributed under the [MIT License](LICENSE).
