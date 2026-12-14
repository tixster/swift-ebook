# Prepare an illustrated edition

Choose how pages turn, group illustrations, check a store profile and make a sample.

## Read in either direction

```swift
import EBOOK

let story = try EBOOK.Builder(title: "旅", authors: ["Alex"], language: "ja")
    .setReadingDirection(.rightToLeft)
    .applyTheme(.lightNovel)
    .addTitlePage(illustrator: "Yuki")
    .addChapter(id: "story", title: "第一章", blocks: [
        .paragraph([.ruby("旅", reading: "たび"), .text("の始まり")])
            .writingMode(.verticalRL).lineBreak(.strict),
        .paragraph("2026").direction(.leftToRight)
    ])
    .addCredits(title: "制作", entries: [("イラスト", "Yuki")])
    .build()

let profile = EBOOK.EPUBProfile.appleBooks(startPage: .chapter("story"))
let issues = try story.validate(for: profile)
let edition = try story.epub(profile: profile)
```

Page progression controls the EPUB 3 spine. Choose `.leftToRight`, `.rightToLeft`,
`.default` or nil to omit the attribute. Set `pageProgressionDirection` directly
on an editable book or a native EPUB builder. Supply pages in reading order.
EPUB 2 and FB2 exports omit the spine setting. Ruby becomes a parenthesized
reading in FB2. Readers vary in support for CSS writing modes and page breaks.

## Compose pages and styles

Apply `.classic`, `.minimal`, `.lightNovel`, `.manga` or a custom `BookTheme`.
Use `body`, `chapterTitle`, `illustration` and `rule` to append rules. A theme
uses a shared stylesheet for existing and future XHTML documents.

Set the cover with `setCover(data:)` and reuse the same bytes in
`addTitlePage(cover:)`. The latter falls back to the publication title and
authors. Use `addDedication`, `addEpigraph`, `addPreface`, `addAfterword`,
`addAboutAuthor`, `addCopyright`, `addGlossary` and `addCredits` in reading
order. Pass localized titles and role labels through the entries overload.
Use `addPage` for other semantic pages.

Call `addIllustrations(title:images:layout:)` with a nonempty list. To supply
alternative text and captions use the `illustrations:` overload.

- `.continuous` keeps all images in one document.
- `.onePerPage` creates a linear document per image with one contents entry
  for the group. Actual pagination depends on the reader.
- `.fixedLayout` uses the raster dimensions for each EPUB 3 viewport.
  Supply images with readable dimensions and no captions. The text chapters
  can still reflow. FB2 receives the images as sections.

## Decorate chapter titles and scene breaks

Use a bottom border to keep the line attached to each EPUB chapter title.
The border follows the text color by default. Set the heading width to control
the length of the line.

```swift
let theme = BookTheme().chapterTitle(
    BookStyle().textAlignment(.center).width(.percent(60))
        .margin(.horizontal, .auto).padding(.bottom, .em(0.5))
        .borderBottom(width: .px(1), style: .solid)
)

let novel = try EBOOK.Builder(title: "Novel", authors: ["Alex"], language: .english)
    .applyTheme(theme)
    .addChapter(title: "Chapter 1", blocks: [
        .paragraph("At sunrise we left."),
        .separator(.text("* * *")),
        .paragraph("By dusk we were home.")
    ])
    .build()
```

Use `.separator(.line)` or the equivalent `.separator` for a horizontal rule.
EPUB uses an XHTML rule and Markdown uses `---`. FB2 uses a centered paragraph
containing `────────────`. To choose other symbols, pass
`.separator(.text("–––"))`. Text separators use a centered paragraph with no indent.

When a linked theme or inline style gives the opening h1 a visible bottom
border, Markdown adds `---` after the heading. FB2 adds a centered line of
box-drawing characters as the last paragraph inside the title. Some readers
may include this line in their contents list. EBOOK keeps it out of navigation
labels on import. Only simple h1 rules and inline `border-bottom` declarations
are considered for this conversion.

For a centered ornament, pass image bytes to `.separator(.image(data: pngData))`
in the EBOOK builder. The default width is 30%. Append `.width(.em(5))` to
override it. FB2 readers vary in CSS support. Markdown preserves text and
images but drops the layout styles.

## Combine distribution profiles

```swift
import EBOOK
import EPUB

func publish(_ book: EBOOK) throws -> EPUB {
    let profiles: [EBOOK.EPUBProfile] = [
        .appleBooks(startPage: .chapter("story")), .kindle, .kobo
    ]
    let issues = try book.validate(for: profiles)
    for issue in issues { print(issue) }
    return try book.epub(profiles: profiles)
}
```

The Apple Books start page and Kindle contents link share one landmarks list.
Validation checks the combined EPUB, including the final archive size for Kobo.
Shared diagnostics appear once. Use `.universal` for all four stores, or
`[.universal, .appleBooks(startPage: .chapter("story"))]` to customize the defaults.

Order and repeated profiles have no effect. An empty array selects standard EPUB 3.
Explicit Apple Books options can be supplied in separate entries. Two distinct
values for the same option produce a `conflictingAppleSetting` issue. Resolve
conflicts before export, even when passing `allowingIssues: true`.

## Check a distribution profile

Use `validate(for:)` to inspect selected issues before export. The checks cover
local links and the following profile-specific cases.

| Profile | Behavior |
| --- | --- |
| `.standard` | Ordinary EPUB 3 output. |
| `.universal` | Apple Books, Kindle, Kobo and Google Play Books combined. |
| `.appleBooks` | Start landmark, scroll axis, automatic specified-fonts for embedded fonts and a 5.6 megapixel interior image check. |
| `.kindle` | Adds the HTML contents document to the reading order and a TOC landmark. Advises using PNG or JPEG. |
| `.googlePlayBooks` | Checks scripted resources, supported image types and animated GIFs. |
| `.kobo` | Measures the compressed EPUB against a 100 MB limit. |

Store profiles throw `EBOOK.ProfileError` for blocking issues. Missing cover,
unreadable dimensions and nonpreferred image formats are advisory.
`allowingIssues: true` skips profile checks. Native export errors still apply.
Review the result with EPUBCheck and test in the intended reader before distribution.

Sources include the [Apple Books Asset Guide](https://help.apple.com/itc/booksassetguide/en.lproj/static.html),
[Kindle navigation guidelines](https://kdp.amazon.com/en_US/help/topic/GY3AD8C6C6GAG42N),
[Google Play Books EPUB requirements](https://support.google.com/books/partner/answer/3316879)
and [Kobo file limits](https://kobowritinglife.zendesk.com/hc/en-us/articles/360059386271-File-Types-Sizes).

## Prepare artwork and embedded fonts

```swift
import EBOOK
#if canImport(FoundationEssentials)
    import FoundationEssentials
#else
    import Foundation
#endif

func prepare(scans: [Data]) throws -> EBOOK {
    let pages = try EBOOK.splittingSpreads(scans, minimumAspectRatio: 1.25, direction: .rightToLeft)
    let book = try EBOOK.Builder(title: "Art", language: "ja")
        .setReadingDirection(.rightToLeft)
        .addIllustrations(title: "Art", images: pages)
        .build()
    return try book.optimizingImages(maxWidth: 1600, maxHeight: 2400, quality: 0.85, format: .jpeg)
}
```

Split scans before adding pages. Detection uses encoded width divided by height.
For rotated scans, normalize orientation first. The image optimizer re-encodes
local static JPEG and PNG resources, strips EXIF and keeps resource IDs. JPEG
flattens transparency. Format changes rewrite known file references and can
fail on scripts or markup with opaque links. Apple platforms use ImageIO.
Linux checks for ImageMagick at `/usr/bin/magick` or `/usr/bin/convert`.
macOS and Linux can also use `.imageMagick(url)` with an explicit executable.

On macOS and Linux pass a trusted local [FontTools](https://fonttools.readthedocs.io/en/latest/subset/)
`pyftsubset` executable URL to `book.subsettingFonts(using: url)`. A closure
overload accepts a font engine on any platform. Include any CSS-generated
or dynamic characters via `additionalText`. These operations are synchronous
and opt-in. Keep the originals and check glyph coverage after subsetting.

## Combine volumes and select chapters

`try EBOOK.merging([first, second])` namespaces document and resource paths,
groups the contents and preserves the volumes’ covers. The first volume supplies
the default metadata and page direction. Pass `metadata:` to override the
bibliography or `strategy: .flat` to concatenate without volume headings.

`try book.sample(chapterCount: 3)` returns the first three linear documents.
`try book.splitting(by: .chapterCount(20))` returns groups of up to twenty.
Title and illustration pages count as linear documents. Supplementary files
are included as whole linked documents. Links to omitted chapters become
plain text spans. Inspect shared notes and dynamic content before releasing
a sample because a linked file may contain material from later chapters.
