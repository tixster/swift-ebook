# ``EBOOK``

Author editable books and export them to EPUB, FictionBook, Markdown and CBZ.

## Overview

`EBOOK` holds a common publication model with metadata, ordered documents,
resources, navigation, and an optional cover. Use the builder for authoring
and fluent edits for changes to an existing value.

Use the EPUB or FB2 module directly when editing a native file and retaining
its package structures matters. An `EBOOK` import extracts the publication
into the common model. Export writes a new publication from that model.

Markdown and CBZ readers first materialize the book as EPUB. Pass the
Markdown format explicitly for in-memory data. CBZ export retains only
raster pages. Use EBOOKMarkdown and CBZ directly for standalone format tools.

## Converting publications

Use `try EBOOK.convert(from: input, to: output)` to infer the formats from
the input publication and output URL. Use `try EBOOK(contentsOf: directory)`
to import numerically ordered Markdown files and images under `images/`.
Pass a new directory URL as output to split the book into Markdown chapters.
Native EPUB, FB2, EBOOKMarkdown and CBZ values conform to ``EbookConvertible``.
Use `ebook()` to obtain the editable model and `convert(to:)` to inspect
serialized bytes and conversion warnings.

## Exporting a Markdown directory

Call `try book.writeMarkdownDirectory(to: directory)` with a new file URL.
Use `book.chapterGroups()` to preview how navigation and heading boundaries
group linear documents. To keep one chapter per linear document, pass
`splitting: .readingOrder` to `writeMarkdownDirectory` or `markdown`.
Use `.tableOfContents` to group continuations up to the next navigation target.
The exporter numbers chapters in reading order, writes their images
under `images/`, and uses relative URLs in the Markdown. It keeps remote URLs
external. The directory includes a versioned `metadata.json` and, when
available, the cover image under `images/cover.<extension>`. Importing
the directory restores the publication metadata, cover and reading direction.
Older directories use the folder name as title. Use `try epub.markdown()`
for the Markdown model and `book.markdown()` on EBOOK for a single string
with embedded images.

## Reading without an editable import

Use `EBOOK.inspect(url)` to get the format, metadata, embedded cover, and
primary chapter count. Pass `including: [.metadata, .chapterCount]` to avoid
loading cover bytes. If you already have a reader, call `reader.inspect()`
to reuse it. Inspection opens the native publication even when you select
only metadata. For a partial FB2 parse, use `EBOOK.readMetadata(from:)`.

The reader exposes chapter IDs in reading order. Use `chapter(id:)`,
`previousChapter(before:)`, and `nextChapter(after:)` to load a chapter.
An unknown ID throws. Moving past either end returns nil.

```swift
import EBOOK
import Foundation

func firstMatch(in url: URL, query: String) async throws -> BookLocator? {
    let reader = try EBOOK.Reader(contentsOf: url)
    for try await match in reader.search(query, options: [.caseInsensitive], limit: 1) {
        return match.locator
    }
    return nil
}
```

Save a locator with the edition you searched. Use `reader.resolve(locator)`
to retrieve the chapter and UTF-16 offset into its plain text. A fragment
identifies an element in the chapter and shifts the origin of the offset
to its first text. Missing fragments and offsets outside character boundaries
throw. Progress divides the book equally among primary chapters.

For text-weighted progress, `textProgress(at:)` visits every primary chapter.
Use `preview(maxCharacters:)` for a short excerpt. Resolve ordinary links with
`resolveLink(_:from:)` and note references with `resolveNote(_:from:)`.
The latter also reads notes in supplementary documents.

Use `chapterHTML(id:resourceURL:)` to obtain XHTML with local images embedded
or provide a closure mapping assets to application URLs. Output can include
scripts and external links from the publication.

## Managing primary chapters

`reorderingChapter(id:to:)` accepts a zero-based primary index.
`renamingChapter(id:title:)` updates matching navigation labels, the XHTML
title and a matching plain title heading. `removingChapter(id:)` promotes
surviving navigation children and keeps assets. Known references from other
documents or stylesheets prevent removal.

`mergingChapters(ids:)` joins XHTML bodies in the requested order and
rewrites static links relative to the first chapter. Resolve duplicate
element IDs before merging. Styles are shared across the resulting document.

## Topics

### Guides

- <doc:AuthoringAndConversion>
- <doc:Publishing>
- <doc:SearchBlocksAndOptimization>
