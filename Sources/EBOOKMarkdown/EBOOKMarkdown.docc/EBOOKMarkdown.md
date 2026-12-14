# ``EBOOKMarkdown``

Read and write chapter-oriented Markdown using the Swift Markdown parser.

## Overview

Each top-level H1 starts a chapter. A preamble becomes its own chapter.
The parser preserves straight quotes and literal dashes. Empty anchors of
the form `<a id="target"></a>` preserve internal link targets across chapters.
Other embedded HTML is treated as text. Each chapter gets at most one
top-level H1 when written. Additional H1 headings become H2 headings.

```swift
import EBOOKMarkdown

var manuscript = EBOOKMarkdown(parsing: "# Intro\n\nA *short* chapter.")
manuscript.chapters[0].content.append(.element(.init("p", children: [.text("End.")])))
print(manuscript.markdown())
```

Directory import reads visible regular UTF-8 files with the extension
`.md` or `.markdown` in numeric filename order. It skips symlinks and
subdirectories. Use the EBOOK adapter to supply image data or produce EPUB.
A directory written by EBOOK also contains `metadata.json`. The initializer
restores contributors, series, extended fields and the referenced cover image.
If the JSON is absent the directory name supplies the title.
Export normalizes formatting and may flatten unsupported markup.

## Authoring

```swift
import EBOOKMarkdown

let draft = try EBOOKMarkdown.Builder(title: "Journey", authors: ["Ada"], language: .english)
    .addChapter(id: "start", title: "Start", markdown: "A **new** route.")
    .addChapter(title: "Log") {
        BookBlock.paragraph("Day one.")
        BookBlock.quote([.paragraph("A clear sky.")])
    }
    .build()
let revised = try draft.addingChapter(title: "End", blocks: [.paragraph("Home.")])
print(revised.markdown())
```

Use `Builder(editing:)` to extend a draft. The builder and value API support
portable chapters, embedded images, illustrations and cover metadata.
A single Markdown file omits publication metadata. Convert the model
directly with the EBOOK module to retain title, language, authors and cover.
Audio, video, attachments and structured note references require a richer format.
When opening a directory through EBOOK, local image references resolve
under `images/` and chapter links are mapped to the generated documents.
