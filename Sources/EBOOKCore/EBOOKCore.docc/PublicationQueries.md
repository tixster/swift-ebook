# Query publication XML

Use ``PublicationXPath`` to select elements, attribute values, and text
without mutating the source. Results are snapshots in document order.

```swift
let query = try PublicationXPath("//xhtml:p[contains(@class,'caption')]")
for document in book.chapters {
    for match in try document.root.xpath(query) {
        print(match.name, match.attributes, match.value)
    }
}
```

`EPUB.xpath(_:namespaces:)` queries the OPF package. Supply `in:` with
a manifest ID to query an XML resource. `FB2.xpath(_:namespaces:)` reads
the native FictionBook tree, including secondary bodies and binaries.
`EBOOK.xpath(_:in:namespaces:)` uses the current editable document.

## Supported location paths

- Use `/` for children and `//` for descendants. Use `*` as a wildcard.
- Filter siblings with `[1]`, `[last()]`, `[@id]`, `[@id='map']`,
  `[contains(@class,'note')]`, or `[local-name()='section']`.
- End a path with `/@src`, `/@*`, or `/text()`. Element values include
  all descendant text. A direct `text()` selects only immediate text nodes.
- Unprefixed element names match local names across namespaces. Use prefixes
  for a specific namespace. Built-ins include `fb`, `xhtml`, `xlink`, `svg`,
  `epub`, `opf`, `dc`, and `xml`. Pass `namespaces:` to add or override aliases.

This portable subset does not support unions, parent axes, arithmetic,
general boolean expressions, or aggregate functions such as `count()`.
Unsupported expressions throw. A valid query with no results returns an
empty array. Selecting large elements such as the entire FictionBook root
materializes their text, including embedded Base64.
