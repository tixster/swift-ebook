# Search, author, and optimize a publication

Search the same visible text that `plainText()` returns, inspect structured
blocks, and export a revised copy.

## Find and replace

```swift
let hits = try book.search("Москва", options: [.wholeWords, .caseInsensitive])
for hit in hits {
    print(hit.chapterTitle, hit.context, hit.range)
}
let edited = try book.replacingText("Москва", with: "Казань", in: "intro",
                                    options: [.wholeWords])
let numbers = try book.search(#"\d+"#, options: [.regularExpression])
```

Search uses linear chapters by default. Pass `.includingSupplementary` or
specify a document ID to search outside the main reading order. Both search
and replacement are available directly on individual documents.

A match range uses UTF-16 offsets in the chapter's original `plainText()`,
including alternative text. Context length counts Swift characters per side.
Whitespace is collapsed and block boundaries become line breaks.
`.diacriticInsensitive` folds accents in both the text and the expression.
Regular expressions use Foundation syntax. Empty matches are skipped.

Replacement inserts literal text into the first matched run and retains
the original elements and attributes. An image description match updates
its alt attribute. A match across a structural line or table cell boundary
throws. The original book stays unchanged.

`book.statistics` covers the main chapters. `chapter.statistics` evaluates
one document. Character counts use Swift characters. Word counts use
contiguous runs of letters and digits, so results for languages without
space-delimited words are approximate. Paragraphs count visible paragraph
elements. Illustrations count image occurrences, including repeats.
Reading time is in seconds at 200 words per minute by default.

## Author semantic blocks

```swift
let draft = try EBOOK.Builder(title: "Trail", authors: ["Ada"], language: .english)
    .addChapter(id: "intro", title: "Opening") {
        BookBlock.heading("Opening")
        BookBlock.paragraph([.text("Read "), .bold([.text("carefully")])])
        BookBlock.quote([.paragraph("Follow the river.")])
        BookBlock.list(ordered: true, items: [[.paragraph("Pack")], [.paragraph("Walk")]])
    }
    .build()
let blocks = draft.chapters[0].blocks
```

Read the same block types with `epub.blocks(in: resourceID)` or
`fb2.blocks(in: sectionLocation)`. The model represents common structure
and inline formatting. Rebuilding with `replacingBlocks(_:)` can discard
unmodeled XML, custom attributes, and anchors. Use XML editing when those
details matter. Native FB2 image references are fragment IDs.

Set block attributes directly when creating XHTML. Inline CSS applies to
the element and a class can reference rules from a linked stylesheet.

```swift
let lead = BookBlock.paragraph("Start here.", attributes: ["class": "lead"])
    .attributes(["id": "start"])
    .style("text-indent: 0")
```

Use typed tags and attributes or keep custom qualified XML names:

```swift
var link = EBOOK.Element(.a, text: "Next", attributes: [.href: "next.xhtml"])
link.attributes[.class] = "next"
link.attributes["data-page"] = "2"
let paragraph = EBOOK.Element(.p, children: [.element(link)])
```

## Optimize a copy

```swift
let result = try book.optimized(options: [
    .deduplicateResources, .removeUnusedResources, .removeEmptyChapters,
    .normalizePaths, .cleanMarkup
])
print(result.report.savedBytes, result.report.removedResources, result.report.blockers)
try result.book.write(to: output, as: .epub, compression: .deflate)
```

Each pass is opt-in. The report measures the difference in uncompressed
document markup and local resource bytes. The final ZIP also contains
generated metadata, navigation, and archive overhead. Use `.stored` to
disable compression. EPUB mimetype is always stored. Raw FB2 ignores this option.

- Empty chapter removal keeps referenced chapters, parent navigation entries,
  non-prose content, and at least one primary chapter.
- Unused resource removal follows document links, navigation, cover references,
  and linked stylesheets. Review the report for custom reference schemes.
- Deduplication redirects matching local bytes with the same media type,
  excluding stylesheets and resources with manifest properties.
- Path normalization replaces whitespace with hyphens and skips collisions.
- Markup cleanup strips comments and unwraps unadorned spans outside protected
  markup. Review styles that select spans by tag.
- Scripts, custom base URLs, and opaque XML resources can prevent reliable
  link updates. Their IDs appear in `blockers` and the link-dependent passes
  are skipped together.
