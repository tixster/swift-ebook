# Query publication XML

Use XPath 1.0 to read a book, its resources, or an editable element.
`FB2` queries the FictionBook document, including secondary bodies and binaries.
`EPUB` queries the OPF package by default. Pass `in:` with a manifest ID to
query a resource. For `EBOOK`, pass `in:` with a chapter ID.

## Choose a result type

```swift
let sections = try fb2.xpath("//fb:body/fb:section/@id")
let count = try fb2.xpathNumber("count(//fb:section)")
let title = try epub.xpathString("normalize-space(//dc:title)")
let hasImage = try epub.xpathBool("boolean(//xhtml:img)", in: "intro")
```

`xpath` returns an array of node snapshots in document order. An empty node
set produces an empty array. An element's value includes all descendant text,
which can include Base64 data for a FictionBook root.

The scalar methods require the expression to return a `Double`, `String`, or
`Bool` respectively. Use XPath's `number()`, `string()`, or `boolean()` for an
explicit conversion. A type mismatch throws a ``PublicationXPath/Failure``.
For a result whose type is unknown in advance, pass a compiled query to
`evaluateXPath` and switch over ``PublicationXPath/Result``.

## Bind variables and select a context

Bind values by name without the dollar sign. Values are passed separately
from the expression, so quotes in a title or ID need no XPath escaping.
Literal strings, numbers, and booleans work directly. For Swift variables,
use `.string(id)`, `.number(Double(limit))`, or `.boolean(enabled)`.

```swift
let query = try PublicationXPath(
    "count(./fb:p) >= $minimum",
    relativeTo: "//fb:section[@id=$id]"
)
for id in ["first", "second"] {
    let longSection = try fb2.xpathBool(query, variables: ["id": .string(id), "minimum": 5])
    print(id, longSection)
}
```

The selector and the expression share namespace aliases and variable values.
`relativeTo:` must select exactly one element or evaluation throws
`expectedSingleElement`. Relative paths can access ancestors and siblings
in the same document. Use `.//` to search within the selected subtree.
A leading `//` starts at the document root.

```swift
let alt = try epub.xpathString(
    "string(@alt)", in: "intro",
    relativeTo: "//xhtml:img[@id=$id]", variables: ["id": "map"]
)
let paragraphs = try chapter.root.xpath("./xhtml:body//xhtml:p")
```

An `EBOOK.Element` is the context for its own queries. It is serialized as
a standalone tree. To access ancestors outside that tree or inherited
namespace bindings, query the enclosing chapter with `relativeTo:`.

## Namespaces and reuse

Unprefixed names select nodes without a namespace. Use `//xhtml:p` for XHTML,
`//fb:p` for FictionBook, or `//*[local-name()='p']` across namespaces.
Raw `text/html` resources use HTML parsing and unprefixed element names.
Built-in aliases include `fb`, `xhtml`, `xlink`, `svg`, `epub`, `opf`, `dc` and
`xml`. Pass `namespaces:` to add or override aliases. For a qualified
variable such as `$v:label`, bind the key `"v:label"` and supply the `v` alias.

Each ``PublicationXPath`` owns its compiled XML2 expression and optional
selector. Calls borrow the query and create fresh variable bindings.
Reuse a query sequentially across documents and compile a separate query
in each concurrent task. FB2 and OPF queries run under the book lock
against the live DOM. Book copies share the DOM until a mutation requires
an independent XML2 clone.
