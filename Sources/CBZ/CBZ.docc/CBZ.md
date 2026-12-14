# ``CBZ``

Read and write ZIP archives of ordered raster pages.

## Overview

```swift
import CBZ
import Foundation

var comic = try CBZ(contentsOf: URL(fileURLWithPath: "issue.cbz"),
                    limits: .init(maximumEntries: 500, maximumResourceBytes: 20_000_000,
                                  maximumTotalBytes: 300_000_000))
comic.pages.reverse()
try comic.write(to: URL(fileURLWithPath: "reversed.cbz"))
```

The reader orders page paths numerically, checks entry sizes and checksums,
and detects raster types from signatures. It retains compressed image files
in memory without decoding pixels. The writer numbers pages in array order.
Archive filenames, directory structure and auxiliary metadata such as
ComicInfo.xml are discarded. Set reading limits for untrusted archives.

## Authoring

```swift
import CBZ
import Foundation

let bytes = try Data(contentsOf: URL(fileURLWithPath: "page.png"))
let comic = try CBZ.Builder(title: "Issue 1")
    .addPage(data: bytes)
    .addChapter(title: "Gallery", blocks: [.image(data: bytes)])
    .build()
let revised = try comic.addingPage(data: bytes)
```

The first page serves as the cover. Setting a cover replaces the first page
or adds it to an empty comic. Chapter operations accept embedded raster
images and sections of images. Text blocks throw an error. Archive output
stores the page sequence. Metadata and chapter labels are not serialized.
