# Reading and editing an EPUB

Inspect a package, extract content, and apply validated edits.

## Inspect reading order and resources

```swift
import EPUB
import Foundation

func inspectEPUB(at url: URL) throws {
    let book = try EPUB(contentsOf: url)
    print(book.version, book.title ?? "", book.authors)
    print(try book.tableOfContents())

    for item in book.xhtmlReadingOrder {
        let chapter = try book.xhtml(resourceID: item.resourceID)
        print(chapter.blocks.map(\.plainText).joined(separator: "\n"))
    }

    if let cover = book.coverImage {
        let bytes = try book.resourceData(id: cover.id)
        print("Cover size:", bytes.count)
    }
}
```

`readingOrder` is the package spine. `xhtmlReadingOrder` gives the XHTML
projection. Inspect `contentBlocks` for images, lists, and tables. Use
`XHTMLDocument.body` to traverse mixed text and elements with their attributes
in document order. Use `resource(for:from:)` to resolve a chapter image. Manifest
resources expose their media type, properties, and location. Remote
resources are returned as references and stay unfetched. To select a
different rootfile in a multi-package container, inspect `packagePaths`
and pass the desired path as `packagePath:` when opening.

## Batch changes to an existing book

```swift
import EPUB
import Foundation

func reviseEPUB(input: URL, output: URL) throws {
    let book = try EPUB(contentsOf: input)
    let revised = try book.edit { draft in
        try draft.setTitle("Field Notes, Revised")
            .addMetadata(.dublinCore(.subject, "Travel"))
            .insertContentDocument(.init(
                id: "preface", title: "Preface",
                blocks: [.init(content: [.text("A note to the reader.")])]
            ), at: 0)
    }
    try revised.write(to: output)
}
```

The editor also replaces or removes XHTML, changes navigation labels,
moves spine items, and replaces local resource data. Apply related
changes in one edit so validation sees the final book. The source value
remains usable if an edit throws. `replaceTitle(with:)` offers a
mutating shortcut. Writing to a URL replaces the file atomically.

## Diagnose a damaged package

```swift
import EPUB
import Foundation

func printEPUBDiagnostics(at url: URL) throws {
    let book = try EPUB(contentsOf: url, mode: .recovery, linkValidation: .onOpen)
    print(book.diagnostics)
    print(book.linkDiagnostics())
}
```

Opening defaults to strict package reading and on-demand link validation.
Use `.onOpen` when you need links checked during open. Recovery reports
supported conformance issues while exposing available content. Invalid
containers and unsupported input can still throw. Encrypted resources
can remain opaque, and signed publications reject edits that would
invalidate their signatures.

## Replace XHTML while keeping the manifest ID

```swift
import EPUB

func replaceChapter(in book: EPUB, resourceID: String) throws -> EPUB {
    let replacement = try EPUB.XHTMLDocument(
        title: "Route update", language: .english,
        blocks: [.init(content: [.text("Use the north trail.")], attributes: ["id": "route"])]
    )
    return try book.edit { draft in
        try draft.replaceXHTML(id: resourceID, with: replacement)
            .setNavigationLabel(id: resourceID, to: "Route update")
    }
}
```

Use the ID of an existing XHTML spine resource. Include anchors that other
chapters, the navigation, or page lists still reference. When replacing
content with a different set of anchors, update references in the same
transaction. `replaceXHTML` keeps the existing manifest ID and path.
`replaceContentDocument(with:)` accepts a generated chapter model.
`replaceResourceData(id:with:)` handles byte-level changes to local
assets such as CSS and images. Keep the replacement compatible with the
resource's declared media type.

Use `moveSpineItem(from:to:)` to reorder reading, `setSpineItemLinearity`
to control sequential reading, and `removeContentDocument` to remove the
document and related spine or navigation entries. Removing a chapter can
invalidate links from other chapters. Make those link edits in the same
closure. When editing raw OPF metadata use the editor's
`metadataEntries` with `addMetadata`, `replaceMetadata`, or
`removeMetadata`. Use `setIdentifier` to change the package identifier
through the editor.

## Resolve links and notes in context

`tableOfContents()` returns nested navigation items with their original
`href`. For a local target, `target` exposes the archive path, the manifest
resource when declared, and the decoded fragment. Use the manifest resource
ID to parse the XHTML or read its bytes with `resourceData(id:)`. Pass the
originating document's ID when resolving an image or note link so the resolver
can apply its base URL.

When an EPUB 3 book is opened in recovery mode, unreadable XHTML navigation
can fall back to the NCX declared by `spine@toc`. Use
`tableOfContentsWithDiagnostics()` to read the items, the source resource,
and the recovery diagnostic together.

Choose separate validation policies for links, fixed layout, and media
overlays when opening a file. For example, an importer can check links
during open and defer fixed-layout and overlay validation until it needs
those features. Recovery mode exposes diagnostics for supported issues,
and methods such as `pageListDiagnostics()` and `landmarkDiagnostics()`
provide detail for individual navigation structures.
