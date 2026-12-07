# Working with rich text, notes, and shared metadata

Use the same value types in EPUB and FictionBook builders.

## Model a formatted paragraph and a typed note

```swift
import EBOOKCore

let source = Note(id: "survey", blocks: [
    TextBlock(content: [.text("Topographical survey, 1924.")])
])
let paragraph = TextBlock(content: [
    .text("See the "),
    .italic([.text("expedition map")]),
    source.reference(),
    .text(".")
], attributes: ["id": "map-reference"])

print(paragraph.plainText)
```

Pass the paragraph in an EPUB chapter's `blocks`, or pass its `content`
and `attributes` to an FB2 `.richParagraph`. Inline nodes include text,
links, formatting, and typed note references. Format-native writers
materialize notes in book context. You can reuse a note definition across
chapters. Reusing its ID with a different definition is an error. Use
`EPUB.resolveNote(_:from:)` or `FB2.resolveNote(_:)` to inspect a reference
in an existing book, including resolved note content and backlinks.

## Retain repeated bibliographic fields

```swift
import EBOOKCore

var metadata = PublicationMetadata(
    title: "Field Notes",
    authors: ["Alex Rivera"],
    language: "en"
)
metadata[.subject] = ["Travel", "Cartography"]
metadata[.language] = ["en", "fr"]
print(metadata.title ?? "", metadata.languages)
```

The shared model represents repeated Dublin Core fields, contributors with
roles, and series. Additional entries and vocabulary mappings carry
extension metadata. Native EPUB metadata and the FB2 description expose
format-specific details.

`MediaType` identifies resource types, and `LinkDiagnostic` provides
structured information about unresolved references returned by the native
readers.

## Inspect inline markup and note targets

`TextBlock.kind` distinguishes headings and paragraphs. The
`attributes` dictionary keeps structural values such as `id`, `class`,
and `style`. Inspect `RichText.Inline.kind` and `formatting` when you need
to display or translate inline markup. Follow `children` recursively to
preserve nested formatting and links. Each format maps the inline kinds
it supports. Use the original native document or editable XML tree where
you need the complete markup.

A link with a semantic note role can be resolved against its original
publication. In EPUB, this example resolves a direct inline note link
in each projected paragraph. For a link nested inside formatting, also
visit that inline node's children.

```swift
import EBOOKCore
import EPUB

func notes(in book: EPUB, chapterID: String) throws -> [ResolvedNote] {
    let chapter = try book.xhtml(resourceID: chapterID)
    return try chapter.blocks.flatMap(\.content).compactMap { inline in
        guard case let .element(link) = inline, link.linkRole == .noteReference else {
            return nil
        }
        return try book.resolveNote(link, from: chapterID)
    }
}
```

FictionBook uses `resolveNote(_:)` on the book because its local anchors
share one XML document. Use the returned `ResolvedNote` to read note
blocks and backlink information.
