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

## Parse plain text with notes

Use ``RichText/parse(_:glossary:kind:)`` for inline content or ``BookBlock/parse(_:glossary:kind:)`` for a
sequence of paragraphs separated by blank lines. Single line breaks remain
in the text. Both methods recognize the same four forms.

| Input | Link text | Note content |
| --- | --- | --- |
| `[ford]{Shallow crossing}` | ford | Shallow crossing |
| `^[Check water levels]` | Automatic number | Check water levels |
| `[^1]` | Automatic number | Definition for key `1` |
| `[ridge][^route]` | ridge | Definition for key `route` |

```swift
import EBOOKCore

let blocks = try BookBlock.parse("""
    Take the [ridge][^route] to the [ford]{A shallow crossing.}

    Cross here.^[Check water levels.] Return along the same path.[^route]

    [^route]: See the northern route on the map.
    """)
```

Definitions may precede or follow a reference. Indent continuation lines by
four spaces or one tab. A blank line before a continuation starts another
paragraph. Note bodies support `**bold**`, `*italic*`, and literal `\*`.
Ordinary prose and link labels retain their asterisks.

```swift
let blocks = try BookBlock.parse("""
    Cross here.[^bridge]

    [^bridge]: **History.** The first bridge opened in 1905.

        The *current* bridge opened in 1986.
    """)
```

Use a backslash to escape `[`, `]`, `{`, `}`, `^`, or `\`. For example,
`try RichText.parse(#"\[^1]"#)` produces literal `[^1]`. Keep inline forms
on a single line and escape literal opening brackets in them. Nested notes
and general Markdown are unsupported.

Keys are case-sensitive and cannot contain whitespace. The parser removes
definition lines and throws ``NoteParseError`` for missing, duplicate, or empty
definitions. Unused definitions produce no output.

## Share a glossary and number chapters

Pass the same ``NoteGlossary`` to ``RichText`` or ``BookBlock`` parsing calls
to share definitions. Local keys cannot redefine glossary keys. Use
`NoteGlossary(notes:)` to supply typed notes with different kinds.

```swift
let glossary = NoteGlossary(["route": "See the **northern** route."], kind: .endnote)
var parser = NoteParser(glossary: glossary, scope: .book, style: .superscript)
let first = try parser.parseChapter("Take the [ridge][^route].^[Check the weather.]")
let second = try parser.parseChapter("Return the same way.[^route]")
print(first[0].plainText)  // Take the ridge.¹
print(second[0].plainText) // Return the same way.²
```

A label consumes no number by default. The first unlabeled use assigns the
number and repeated uses keep it. Pass `countLabeled: true` to reserve a number
at the first labeled use. Choose `.bracketed` for `[1]`, `.superscript` for `¹`,
or `.asterisk` for a single `*` on every unlabeled reference.

Call ``NoteParser/parseChapter(_:)`` once per chapter in reading order. The
parser writes explicit labels into the returned blocks. Use `.chapter` to
restart at one per call. Reparse after reordering chapters. The static
parse methods leave automatic numbering to the writer. EBOOK generates a
notes document per chapter, so use a single parser for continuous numbering.

The default kind is `.footnote`. Pass `kind: .endnote` for local definitions
and inline notes. Glossary entries keep their own kind. EPUB 3 uses
`epub:type="footnote"` and `epub:type="endnote"`. Native EPUB 2 output uses a
class for endnotes. FictionBook places endnotes under the second section of
the notes body. Inspect `resolved.note.kind` after resolving a link.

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
