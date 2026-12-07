# Reading and editing FictionBook

Open an FB2 publication, walk its text, and revise the native document.

## Read XML or ZIP

```swift
import FB2
import Foundation

func inspectFB2(at url: URL) throws {
    let book = try FB2(contentsOf: url)
    print(book.title ?? "", book.language ?? "")
    print(book.description?.titleInfo?.keywords?.value ?? "")

    func printText(_ section: FB2.TextSection) {
        print(section.title.map(\.plainText).joined(separator: " "))
        for paragraph in section.paragraphs {
            print(paragraph.plainText)
        }
        for child in section.sections {
            printText(child)
        }
    }

    for body in book.textBodies {
        for section in body.sections {
            printText(section)
        }
    }
}
```

The same initializers detect XML or ZIP from the bytes. Use
`archiveEntry:` with the exact path inside a ZIP that contains multiple
books. `textBodies` includes secondary bodies such as notes, while
`textSection(id:)` finds a section by its XML ID. Inspect `blocks` for
poetry, citations, tables, and images. Use `coverImageReferences` and
`imageReferences` for XLink targets. Pass a local ID without the leading
hash to `resourceData(id:)` or `attachment(id:)`.

## Edit metadata and sections in one transaction

```swift
import FB2
import Foundation

func reviseFB2(input: URL, output: URL) throws {
    let original = try FB2(contentsOf: input)
    let revised = try original.edit { draft in
        try draft.setTitle("Field Notes, Revised")
            .editMetadata {
                $0.titleInfo?.keywords = .init("maps, travel")
                $0.titleInfo?.translators.append(.init(nickname: "A. Translator"))
            }
            .insertSection(.init(id: "preface", title: "Preface", blocks: [
                .paragraph("A note to the reader.")
            ]), at: 0)
    }
    try revised.write(to: output, container: .zip)
}
```

Use a section's `location` to rename, move, replace, or remove it,
including sections without IDs. A location contains the zero-based body
index and the path of child-section indices. Recompute locations after
structural changes when later edits depend on them. The book also exposes
`replacePoem`, `replaceCitation`, and `replaceTable` for targeted changes.
Keep at least one main section and repair affected references in the same
transaction. ZIP writing creates a `book.fb2` entry. Use `.xml` for raw FB2.

## Inspect diagnostics

Open with `mode: .recovery` to inspect conformance issues in a well-formed
FB2 document. Read `diagnostics` for structure and resource issues and
`linkDiagnostics` for broken internal references. Malformed XML and
invalid archives can still throw.

## Edit a poem in its original section

```swift
import FB2

func reviseFirstPoem(in book: FB2, sectionID: String) throws -> FB2 {
    guard let section = book.textSection(id: sectionID) else { return book }
    var revised = book
    for (index, block) in section.blocks.enumerated() {
        guard case var .poem(poem) = block else { continue }
        poem.authors = [.init(content: [.text("Alex Rivera")])]
        try revised.replacePoem(in: section.location, at: index, with: poem)
        break
    }
    return revised
}
```

The targeted replacement methods take the block index within the section,
including its leading image if present. Use the same approach with `replaceCitation`
and `replaceTable` to retain the other content and its ordering.
For multiple structural changes across sections, use `edit` and resolve
locations from the editor after moving or inserting sections.
