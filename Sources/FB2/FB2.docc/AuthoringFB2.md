# Authoring a FictionBook publication

Build sections, notes, metadata, and embedded resources together.

Omit the ID when creating a `BookChapter` or calling `addingChapter(title:blocks:)`
to assign the first available `chapter-N` ID. An input chapter keeps its
optional ID. The resulting book contains the resolved identifiers. The section
title supplies the navigation label. FB2 stores sections in a single XML document.

FB2 uses the first heading as the section title, or generates one from the
chapter title by default. With `includeTitleHeading: false` and no leading heading,
the section has no title and may be absent from the reader's table of contents.

## Use portable chapters and automatic resources

```swift
import EBOOKCore
import FB2
import Foundation

func illustratedGuide(map: Data, font: Data) throws -> FB2 {
    let chapter = BookChapter(id: "intro", title: "Introduction", blocks: [
        .paragraph([.text("Take the trail."), .footnote("Follow the blue markers.")]),
        .image(data: map, alternativeText: "Trail map")
    ])
    return try FB2(title: "Guide", language: "en", authors: [.init(nickname: "Alex")], chapters: [chapter])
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

FB2 stores resource bytes as binaries. Images use local fragment links,
and audio, video and attachments appear as links with text labels. Use
`alt` and `xlink:type` on cover images. XHTML layout attributes such as
`class` are ignored. Stylesheets apply to the book. Embedded font support
depends on the reading app. Lists become numbered or bulleted paragraphs.

```swift
import EBOOKCore
import FB2
import Foundation

func makeFB2(coverPNG: Data) throws -> FB2 {
    let note = Note(id: "date", blocks: [.init(content: [.text("Recorded in 1924.")])])
    let poem = FB2.Poem(parts: [
        .stanza(.init(verses: [
            .init(content: [.text("The ridge above the river")]),
            .init(content: [.text("A line against the sky")])
        ]))
    ])

    return try FB2.Builder(title: "Field Notes", language: .english, authors: [
        .init(firstName: "Alex", lastName: "Rivera")
    ])
    .editMetadata {
        $0.titleInfo?.keywords = .init("maps, travel")
        $0.customInfo.append(.illustrator("Robin Lee"))
    }
    .addSection(.init(title: "Expedition", content: .sections([
        .init(id: "ridge", title: "The ridge", blocks: [
            .richParagraph([.text("From the field journal"), note.reference()]),
            .poem(poem)
        ])
    ])))
    .setCover(.init(data: coverPNG, mediaType: .png))
    .addStylesheet(.css("p { text-indent: 1em; }"))
    .build()
}
```

Use `Section.Content.sections` for nested chapters and `.blocks` for leaf
content. The full section model also supports annotations, formatted
titles, epigraphs, images, citations, and tables. Use typed note references to
generate note sections and backlinks, or supply explicit note sections
with `addNote`. Keep anchor and embedded binary IDs unique.

The builder accepts a typed `FB2.Description` when you already have
metadata. Description groups cover title information, source title
information, document and publication information, custom fields, and
output instructions. Use `metadata` for the common bibliographic
projection. Put embedded files into the book with `addAttachment`
and use local XLink targets beginning with `#` to reference them.

Serialize with `data(container: .xml)` or `data(container: .zip)`.

Pass a BCP 47 language tag, such as `.english` or
`.init(rawValue: "pt-BR")`. The builder's `identifier` sets `document-info/id`
and accepts a typed value such as `.uuid(UUID())`. Use `description.publishInfo?.isbn`
to access an ISBN recorded separately in `publish-info/isbn`. Covers, attachments,
and stylesheets accept MIME constants such as `.png` and `.css`.


## Choose a direct initializer

- `FB2(title:language:authors:sections:notes:cover:…)` derives the
  description from bibliographic fields. It accepts genres, translators,
  illustrators, and series as optional arguments.
- `FB2(description:sections:notes:cover:)` takes the full description
  while generating the main and notes bodies from section arrays.
- `FB2(description:body:notesBody:cover:stylesheets:attachments:)` gives
  control over body titles, languages, epigraphs, and leading images, as
  well as the embedded resources. Use this initializer when importing
  complete FictionBook structure from another model.

```swift
import EBOOKCore
import FB2
import Foundation

func createNativeFB2(mapPNG: Data) throws -> FB2 {
    let authors: [FB2.Author] = [.init(firstName: "Alex", lastName: "Rivera")]
    var documentInfo = FB2.DocumentInfo(
        authors: authors, date: .init("2026-01-15", value: "2026-01-15"),
        identifier: nil, version: "1.0"
    )
    documentInfo.publicationIdentifier = .custom("field-notes")
    let description = FB2.Description(
        titleInfo: .init(
            title: .init("Field Notes", language: "en"), language: "en", authors: authors,
            keywords: .init("maps, travel"),
            translators: [.init(nickname: "A. Translator")],
            series: [.init(name: "Expedition journals", number: 1)]
        ),
        documentInfo: documentInfo,
        publishInfo: .init(publisher: .init("Field Press"), year: "2026"),
        customInfo: [.illustrator("Robin Lee")]
    )
    let note: FB2.Section = .init(id: "survey-note", blocks: [.paragraph("Survey, 1924.")])
    let chapter: FB2.Section = .init(id: "route", title: "The route", blocks: [
        .imageReference(.init(href: "#map", alternativeText: "Map of the ridge")),
        .richParagraph([.text("Follow the ridge."), .element(.init(.link, children: [.text("1")], attributes: ["href": "#survey-note"], linkRole: .noteReference))])
    ])
    return try FB2(
        description: description,
        body: .init(sections: [chapter], language: "en"),
        notesBody: .init(sections: [note]),
        cover: .init(data: mapPNG, mediaType: .png),
        stylesheets: [.css("p { text-indent: 1em; }")],
        attachments: [.init(id: "map", mediaType: .png, data: mapPNG)]
    )
}
```

A body or section can have its own language and formatted title. A
section's content is either a list of child sections or a sequence of
blocks. Use a child section for each part when nesting prose under
another heading. The examples use two note representations. An explicit
note uses a notes-body section ID and local link. A typed `Note` carries
its definition with the reference so the writer can generate the target and
backlinks. Both can appear in a book as long as their IDs are distinct.

## Structure prose beyond paragraphs

```swift
import FB2

let source = FB2.Citation(blocks: [
    .paragraph(.init(content: [.text("Journal entry for the first day.")]))
], authors: [.init(content: [.text("Alex Rivera")])])
let table = FB2.Table(rows: [
    .init(cells: [
        .init(.header, text: .init(content: [.text("Waypoint")])),
        .init(.header, text: .init(content: [.text("Elevation")]))
    ]),
    .init(cells: [
        .init(text: .init(content: [.text("Ridge")])),
        .init(text: .init(content: [.text("1,200 m")]))
    ])
], id: "waypoints")
let section = FB2.Section(id: "route", title: "The route", blocks: [
    .citation(source), .emptyLine, .table(table)
])
```

Poems group verses into stanzas and can carry titles, epigraphs, authors,
and dates. Citations can contain paragraphs, poems, subtitles, and tables.
Table cells retain text styling, spans, and alignment. When opening an FB2,
read `TextSection.blocks` to keep these structures in document order. Use
`paragraphs` for the text of direct paragraph children.
