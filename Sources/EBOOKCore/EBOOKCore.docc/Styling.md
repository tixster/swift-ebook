# Style blocks and inline text

Reuse a declaration list or attach a stylesheet to the book.

## Compose styles

```swift
import EBOOKCore

let body = BookStyle().fontSize(.em(1)).lineHeight(1.5).textIndent(.em(1.5))
let lead = body.textIndent(.px(0)).fontWeight(.bold)
let sheet = BookStylesheet()
    .rule(.body, style: body)
    .rule(.class("lead"), style: lead)
    .rule(.id("map"), style: BookStyle().maxWidth(.percent(100)))
    .rule(.element("blockquote"), style: BookStyle().margin(.horizontal, .em(1)))

let introduction = BookBlock.paragraph([
    .text("Bring "), .text("water").bold().foregroundColor(.hex("#176E85"))
])
.id("intro").class("lead").language(.english).direction(.leftToRight)
.widows(2).orphans(2).pageBreakInside(.avoid)
```

Pass the sheet to a builder's `addStylesheet` method or use `addingStylesheet`
on a book. Use `sheet.css` to inspect the generated rules. Rules keep their
insertion order. Use `.raw("p + p")` for a custom selector.

## Change individual values

```swift
let revised = introduction
    .removeClass("lead")
    .classes(["opening", "first"])
    .class("special", when: true)
    .attribute("data-index", "1")
    .style(lead)
    .removeStyle(.fontWeight)
    .padding(.all, .rem(1))
```

Adding classes preserves order and ignores duplicate names. Read the result
using `markupAttributes` or `inlineStyle`. A string passed to `style` replaces
the raw declaration list. A BookStyle merges declarations by property name.
Shorthands and longhands remain separate CSS properties. Use `clearStyles()`
to remove all inline declarations without removing classes.

## Publication formats

In EPUB 3, use `epubType`, `role` and `ariaLabel` on suitable elements.
The native EPUB 2 writer omits the EPUB 3 type attribute. Check the vocabulary
and styling features supported by your target reader.

FictionBook supports a subset of the markup. Paragraph styles, IDs and language
can be preserved. The native FB2 writer maps bold and italic inline CSS to
semantic elements. It cannot preserve arbitrary XHTML attributes or CSS on
individual words. Use a named style and a stylesheet for reader-specific effects.
