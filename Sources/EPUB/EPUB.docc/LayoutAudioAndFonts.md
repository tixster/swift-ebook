# EPUB layout, audio, and fonts

Use EPUB 3 rendition settings, synchronize narration with text, and embed fonts.

## Fixed layout and mixed reading order

```swift
import EPUB
import Foundation

func makeFixedLayoutEPUB() throws -> EPUB {
    let builder = EPUB.Builder(title: "Atlas", language: .english, identifier: .uuid(UUID()))
    builder.rendition = .init(layout: .prePaginated)
    builder.pageProgressionDirection = .leftToRight
    builder.addContentDocument(.init(
        id: "map",
        title: "Map",
        blocks: [.init(.heading(level: 1), content: [.text("Expedition map")])],
        viewport: .init(width: .pixels(800), height: .pixels(1200))
    ))
    return try builder.build()
}
```

The builder generates the XHTML and table of contents from the page title and blocks.
Set a viewport for fixed-layout XHTML or supply SVG geometry in an SVG page.
For mixed layouts, use a per-spine-item `rendition` override such as
`.init(layout: .reflowable)`. Spine entries also accept `pagePlacement`.
Use `effectiveRendition(for:)` for resolved settings and
`fixedLayoutDimensions(for:)` for the dimensions of a fixed page.
Select `fixedLayoutValidation: .onOpen` to check fixed layouts while opening.

## Attach synchronized narration

```swift
import EPUB
import Foundation

func makeNarratedEPUB(mp3: Data, duration: Double) throws -> EPUB {
    let builder = EPUB.Builder(title: "Read Along", language: .english)
        .addContentDocument(id: "intro", title: "Introduction", blocks: [
            .init(content: [.text("Welcome.")], attributes: ["id": "welcome"])
        ])
        .addAsset(.init(id: "voice", mediaType: .mp3,
                        source: .file(path: "audio/intro.mp3", data: mp3)))

    builder.mediaOverlays = [.init(id: "intro-sync", path: "sync/intro.smil", nodes: [
        .sequence(.init(text: .init(resourceID: "intro"), nodes: [
            .segment(.init(
                text: .init(resourceID: "intro", fragment: "welcome"),
                audio: .init(resourceID: "voice", clipBegin: 0, clipEnd: duration)
            ))
        ]))
    ])]
    builder.mediaOverlayMetadata = .init(narrators: ["Alex Rivera"])
    return try builder.build()
}
```

Provide encoded audio and its duration in seconds. SMIL segments point
to document IDs and optional anchor fragments. Audio clips can be grouped
into nested sequences. A segment without audio describes a text target
alone. Supply per-overlay duration metadata for unbounded local clips.
Read an overlay with `mediaOverlay(for:)`, and use
`mediaOverlayDiagnostics()` to inspect issues such as invalid clip ranges
or missing targets. Media overlays require EPUB 3.

## Enable font obfuscation

Add the optional SwiftPM trait to the package dependency.

```swift
.package(
    url: "https://github.com/tixster/swift-ebook.git",
    from: "0.1.0",
    traits: ["EPUBFontObfuscation"]
)
```

Register a font as a local asset and reference its path from a stylesheet.

```swift
import EPUB
import Foundation

func addFont(to builder: EPUB.Builder, ttf: Data) {
    builder.addAsset(.init(
        id: "reading-font", mediaType: .trueType,
        source: .file(path: "fonts/reading.ttf", data: ttf),
        obfuscateFont: true
    ))
    builder.addAsset(.init(
        id: "font-css", mediaType: .css,
        source: .file(path: "font.css", data: Data("""
        @font-face { font-family: Reading; src: url(fonts/reading.ttf); }
        body { font-family: Reading, serif; }
        """.utf8))
    ))
    builder.addStylesheet("font.css")
}
```

This example targets EPUB 3. For EPUB 2 use a compatible legacy font
media type. The trait enables creating IDPF-obfuscated fonts and reading
supported obfuscated font data. Use the original font bytes when
authoring. Archive obfuscation depends on the publication identifier.

## Inspect a fixed-layout book and its embedded media

```swift
import EPUB

func inspectMedia(in book: EPUB) throws {
    for item in book.readingOrder {
        print(item.resourceID, book.effectiveRendition(for: item))
        if let dimensions = try book.fixedLayoutDimensions(for: item) {
            print(dimensions)
        }
        if let overlay = try book.mediaOverlay(for: item.resourceID) {
            print(overlay.nodes)
        }
    }
}
```

For an obfuscated font, `resourceData(id:)` returns restored font bytes
when the trait is enabled and the format and obfuscation algorithm are
supported. Without the trait, trying to read a supported obfuscated font
or create an obfuscated asset throws. Ordinary embedded fonts can be
read and written in the default build.
