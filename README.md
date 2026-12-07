# swift-ebook

[![CI](https://github.com/tixster/swift-ebook/actions/workflows/ci.yml/badge.svg)](https://github.com/tixster/swift-ebook/actions/workflows/ci.yml)
[![License MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](LICENSE)
[![Swift 6.4](https://img.shields.io/badge/Swift-6.4-F05138?logo=swift&logoColor=white)](https://www.swift.org/)
[![Swift Package Index](https://img.shields.io/badge/Swift%20Package%20Index-swift--ebook-blue)](https://swiftpackageindex.com/tixster/swift-ebook)
[![Documentation](https://github.com/tixster/swift-ebook/actions/workflows/docs.yml/badge.svg)](https://tixster.github.io/swift-ebook/documentation/)
[![Platforms](https://img.shields.io/badge/Platforms-iOS%2014%2B%20%7C%20macOS%2011%2B%20%7C%20Mac%20Catalyst%2014%2B%20%7C%20tvOS%2015%2B%20%7C%20watchOS%209%2B%20%7C%20visionOS%201%2B%20%7C%20Linux-blue)](#installation)
[![SPM](https://img.shields.io/badge/SPM-compatible-brightgreen)](Package.swift)
[![License: MIT](https://img.shields.io/badge/License-MIT-lightgrey)](LICENSE)

Read, create, edit, and convert EPUB 2, EPUB 3, and FictionBook 2 books in Swift.
Use `EBOOK` to author a book once and export it to both formats. Use `EPUB`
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
| [`EBOOKCore`](Sources/EBOOKCore/EBOOKCore.docc/EBOOKCore.md) | Use shared rich text, typed notes, metadata, media types, and link diagnostics. |

## Installation

Requires Swift 6.4. Apple deployment targets are macOS 12, iOS 15, watchOS 9,
tvOS 15, and visionOS 1. The CI workflow targets Linux with Swift 6.4.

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

Add the products that match the imports in each example. Use `EPUB` and
`FB2` for format-specific work and `EBOOKCore` for shared types.
The optional `EPUBFontObfuscation` trait enables EPUB font obfuscation. See
[EPUB layout, audio, and fonts](Sources/EPUB/EPUB.docc/LayoutAudioAndFonts.md)
for setup and examples.

## Examples by capability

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

### Create EPUB chapters with formatting, notes, lists, and tables

```swift
import EBOOKCore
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
the guides and API reference. The package also configures DocC generation
for all four modules through [Swift Package Index](.spi.yml).

Run the tests in both trait configurations.

```sh
swift test
swift test --traits EPUBFontObfuscation
```

## License

Distributed under the [MIT License](LICENSE).
