# Authoring EPUB 2 and EPUB 3

Generate XHTML and navigation from structured chapters or assemble an EPUB from prepared files.

Use `LanguageTag` to specify a BCP 47 language, for example `.english` or
`.init(rawValue: "sr-Latn-RS")`. The builder generates a UUID by default. To
supply another primary identifier, pass `identifier: .isbn("9780306406157")` or
another `PublicationIdentifier` case. To add an identifier alongside the primary
one, use `builder.addMetadata(.identifier(.issn("1046-8188")))`.

Chapters built from blocks start with an `<h1>` containing the chapter title.
An existing first heading keeps its text and level. Pass `includeTitleHeading: false`
to skip the generated heading while keeping the EPUB table of contents entry.
Complete XHTML documents keep their original headings.

## Use portable chapters and automatic resources

```swift
import EPUB
import Foundation

func illustratedGuide(map: Data, font: Data) throws -> EPUB {
    let chapter = BookChapter(id: "intro", title: "Introduction", blocks: [
        .paragraph([.text("Take the trail."), .footnote("Follow the blue markers.")]),
        .image(data: map, alternativeText: "Trail map")
    ])
    return try EPUB(title: "Guide", language: "en", chapters: [chapter])
        .settingCover(data: map, attributes: ["alt": "Route"])
        .addingFont(data: font, family: "Guide")
        .addingStylesheet("body { font-family: Guide }")
        .addingChapter(id: "end", title: "Arrival", blocks: [.paragraph("Camp here.")])
}
```

The same `BookChapter` works with `Builder.addChapter(_:)` and the value method
`addingChapter(_:)`. Automatic registration shares identical local bytes
of the same media type. Supply `mediaType:` when detection is ambiguous.
Use `addingResource(data:mediaType:)` to embed an unlinked file.

EPUB 3 uses audio and video elements. EPUB 2 uses links to embedded
files. Generated cover pages and chapter images accept XHTML attributes.
The generated source URL takes precedence over a supplied `src`.
Use `addingStylesheet(_:to:)` to target one XHTML chapter. Omitting the
chapter links the stylesheet to current reading chapters and future
chapters in this editing session. Reopening retains the links already
written. For a builder, use `addStylesheet(css:)` for CSS content and
`addStylesheet(_:)` for an existing URL.

## Add complete XHTML documents

```swift
let page = try EPUB.XHTMLDocument(data: xhtmlData)
let book = try EPUB(title: "Guide", language: .english, xhtmlDocuments: [page])
let updated = try book.addingChapter(title: "Arrival", blocks: [.paragraph("Camp here.")])
```

The builder also accepts `addChapter(page)` and `addXHTML(page)`. For an
existing package use `addingChapter(page)` or call `insertXHTML(document:at:)`
with the desired position in an edit closure. The editor updates the
manifest, spine and navigation. Automatic IDs skip occupied IDs and
filenames, including archive files outside the manifest. For example,
`chapter-1` maps to `text-chapter-1.xhtml` alongside the package document.

Set `navigationLabel:` to override the document title. When there is no
title, the first nonempty heading supplies the label, followed by a numbered
fallback. Relative links inside the supplied XHTML are retained. The caller
must supply their targets.

## Generate chapters, navigation, and a cover

```swift
import EPUB
import Foundation

func buildEPUB(coverPNG: Data, version: EPUB.Version = .epub3) throws -> EPUB {
    let note = Note(id: "map-source", blocks: [.init(content: [.text("Survey, 1924.")])])
    let chapter = EPUB.XHTMLContentDocument(id: "route", title: "The route", blocks: [
        .init(content: [.text("Follow the ridge."), note.reference()], attributes: ["id": "ridge"])
    ])

    let builder = EPUB.Builder(title: "Field Notes", language: .english, authors: ["Alex Rivera"], version: version)
        .addContentDocument(chapter)
        .addAsset(.init(
            id: "css", mediaType: .css,
            source: .file(path: "book.css", data: Data("body { line-height: 1.5; }".utf8))
        ))
        .addStylesheet("book.css")
        .addMetadata(.dublinCore(.description, "Notes from the expedition."))
        .setCover(.init(path: "cover.png", mediaType: .png, data: coverPNG, alternativeText: "The ridge"))

    builder.pageList = .init(pages: [.init(label: "1", href: chapter.href + "#ridge")])
    if version == .epub3 {
        builder.landmarks = .init(entries: [.init(label: "Start reading", href: chapter.href, roles: [.bodyMatter])])
    }
    return try builder.build()
}
```

Provide real PNG bytes for the cover. Generated chapters live at archive
root paths such as `text-route.xhtml`. Place related assets at distinct,
unescaped archive paths, and use document-relative links in markup.
The builder generates navigation and materializes typed notes with backlinks.
At least one chapter must be linear. EPUB 2 uses NCX navigation. EPUB 3 uses
an XHTML navigation document and the chapter builder also generates a
compatibility NCX.

## Use structured XHTML

```swift
import EPUB

let list = EPUB.XHTMLDocument.List(.unordered, items: [
    .init(content: [.inline([.text("Compass")])]),
    .init(content: [.inline([.text("Map")])])
])

let chapter = EPUB.XHTMLContentDocument(
    id: "equipment", title: "Equipment",
    contentBlocks: [.list(list)],
    includeTitleHeading: true
)
```

Use the same `contentBlocks:` initializer with `.table`, `.image`, and
`.text` blocks. A table can carry row groups, cells, attributes, and mixed
inline and block content supported by the selected EPUB version.

## Supply prepared resources

The initializer with `assets:`, `readingOrder:`, and `navigationID:`
accepts prebuilt XHTML, SVG, CSS, fonts, and navigation files. IDs link
manifest entries to the spine or navigation. Supply fallback IDs for
resources that need them and inspect the resulting chain with
`fallbackChain(for:)`. Use `packageMetadata` for OPF entries, `contributors`
for roles such as translators or illustrators, and `collections` for
series metadata. EPUB 3 also supports nested `packageCollections` with
their own metadata and resource links. Inspect `pageList()` and
`landmarks()` when reading an existing publication.

### Group resources in EPUB 3

```swift
import EPUB

func groupResources(in builder: EPUB.Builder, chapter: EPUB.XHTMLContentDocument) {
    builder.packageCollections = [.init(
        roles: ["https://example.org/roles#field-notes"],
        metadata: .init(entries: [.dublinCore(.title, "Expedition material")]),
        children: [.init(
            roles: ["https://example.org/roles#chapters"],
            links: [.init(href: chapter.href)]
        )],
        links: [.init(href: chapter.href)]
    )]
}
```

Collection links are relative to the OPF package document. With
builder-generated chapters, the OPF and the chapter share the archive root.
Collections group resources independently of the reading order.

### Provide a fallback for an EPUB 2 resource

```swift
import EPUB
import Foundation

func makeEPUB2WithFallback() throws -> EPUB {
    try EPUB.Builder(title: "Field Notes", language: .english, version: .epub2)
        .addContentDocument(id: "summary", title: "Summary", blocks: [
            .init(content: [.text("A text alternative to the field data.")])
        ])
        .addAsset(.init(
            id: "field-data", mediaType: .xml,
            source: .file(path: "field-data.xml", data: Data("""
            <survey xmlns="https://example.org/survey">Field data</survey>
            """.utf8)),
            fallbackID: "summary",
            requiredNamespace: "https://example.org/survey"
        ))
        .build()
}
```

Here the manifest fallback points to the XHTML chapter's resource ID. An
EPUB 2 custom XML resource may also specify a stylesheet fallback
through `fallbackStyleID`.

## Create an EPUB directly from typed chapters

The initializer with `contentDocuments:` accepts the same typed chapters
and options as the builder in a single call. It generates package navigation,
stylesheet links, and note targets from the supplied input.

```swift
import EPUB
import Foundation

func createIllustratedChapter(png: Data) throws -> EPUB {
    let chapter = EPUB.XHTMLContentDocument(
        id: "route", title: "The route",
        contentBlocks: [
            .text(.init(.heading(level: 1), content: [.text("The ridge")])),
            .image(.init(source: "images/map.png", alternativeText: "Survey map")),
            .text(.init(content: [.link(to: "#equipment", [.text("See equipment")])])),
            .text(.init(.heading(level: 2), content: [.text("Equipment")], attributes: ["id": "equipment"])),
            .table(.init(rows: [.init(cells: [
                .init(.header, content: [.inline([.text("Item")])]),
                .init(content: [.inline([.text("Compass")])])
            ])]))
        ],
        navigationLabel: "Route and equipment"
    )
    return try EPUB(
        version: .epub3, title: "Field Notes", language: .english, contentDocuments: [chapter],
        assets: [.init(id: "map", mediaType: .png,
                       source: .file(path: "images/map.png", data: png))]
    )
}
```

Set `isLinear: false` on supplemental chapters that should remain in the
spine while reading systems can skip them during sequential reading. Use an
anchor in `TextBlock.attributes` when linking to a specific element. Add a
`Cover` separately if the publication should include a designated cover
image and generated cover page.

## Author or parse XHTML independently

```swift
import EPUB
import Foundation

func readChapter(from data: Data) throws -> [EPUB.XHTMLDocument.Block] {
    try EPUB.XHTMLDocument(data: data).contentBlocks
}
```

An `XHTMLDocument` can also be assembled from a title and text or structured
content blocks. Use its `data` property to supply XHTML bytes as a local
manifest asset or to save the chapter outside a publication. Chapter
construction outside a publication does not carry the book-level note
registry. Write typed notes through an EPUB initializer or builder so their
targets can be generated across chapters.

```swift
import EPUB

let appendix = try EPUB.XHTMLDocument(
    title: "Appendix", language: .english,
    blocks: [
        .init(.heading(level: 1), content: [.text("Equipment")]),
        .init(content: [.text("Pack a compass.")])
    ],
    inlineStylesheets: ["body { line-height: 1.5; }"]
)
let asset = EPUB.Asset(id: "appendix", mediaType: .xhtml,
                       source: .file(path: "text/appendix.xhtml", data: appendix.data))
```

Add the resulting asset to the prepared-files initializer alongside the
navigation document. Its path is the target for chapter links, and its
ID is used in spine entries. The native editor's `insertXHTML` can add
the same standalone document to an existing publication and create its
manifest, spine, and navigation entries in one operation.

## Choose native OPF metadata fields

```swift
import EPUB

func addCredits(to builder: EPUB.Builder) {
    builder.contributors = [
        .init(name: "Robin Lee", roles: [.illustrator]),
        .init(name: "Camille Martin", roles: [.translator], language: "fr")
    ]
    builder.collections = [.init(name: "Expedition journals", position: "2.1")]
    builder.addMetadata(.dublinCore(.publisher, "Field Press"))
    builder.addMetadata(.dublinCore(.subject, "Cartography"))
    builder.addMetadata(.dublinCore(.subject, "Travel"))
}
```

Use `EPUB.Collection` for a series or set membership and
`EPUB.PackageCollection` for OPF groups of actual resources. Native
`MetadataEntry` supports Dublin Core entries, EPUB 3 property and link
entries, and EPUB 2 name/content meta entries. A custom EPUB 3 vocabulary
can declare prefixes through `metadataPrefixes`. Inspect
`packageMetadata.entries` when the order and attributes of native entries
matter. Use the shared `metadata` projection to work with bibliographic
fields across formats.


## Choose chapter paths and CSS

```swift
import EPUB

let layout = EPUB.PathLayout(chapters: "Text", images: "Images", stylesheets: "CSS", naming: .slug)
let guide = try EPUB.Builder(title: "Guide", language: .english, pathLayout: layout)
    .addStylesheet(css: ".intro { margin-top: 2em; }")
    .addChapter(title: "First steps", blocks: [
        .paragraph("Welcome").attributes(["class": "intro"]).style("text-align: center")
    ])
    .build()
```

The generated chapter at `Text/first-steps.xhtml` links to `../CSS/style.css`.
The manifest ID stays independent of naming. The default layout preserves
sequential names. Choose `.uuid` for random names or `.contentHash` for
content-based filenames. Paths are relative to the OPF directory. On a
reopened book, set `pathLayout` before adding chapters or assets.
