# ``EBOOKCore``

Share publication metadata, rich text, and notes across ebook formats.

## Overview

The EPUB and FB2 modules project publication content into shared value types.
Use ``PublicationMetadata`` for portable bibliographic information,
``RichText`` and ``TextBlock`` for text, ``Note`` for reusable note definitions,
and ``LinkDiagnostic`` to inspect broken internal references.

## Topics

### Guides

- <doc:RichTextAndNotes>
- <doc:Styling>

### Styles and attributes

- ``BookStyle``
- ``BookStylesheet``
- ``BookTheme``
- ``BookMarkup``
- ``BookStylable``
- ``BookSemantic``
- ``BookRole``
- ``BookDirection``

### Resource extraction

- ``PublicationResourceProviding``
- ``ResourceFilter``
- ``PublicationResource``
- ``ExtractedResource``
- ``PublicationMediaType``

### Reading and queries

- <doc:PublicationQueries>
- ``PublicationXPath``
- ``PublicationXPathQueryable``
- ``PublicationXPathResources``
- ``ReadingLimits``
- ``ImageInfo``

### Content and markup

- ``NoteParser``
- ``NoteGlossary``
- ``NoteParseError``
- ``BookChapter``
- ``BookAssetError``
- ``BookBlock``
- ``BookBlockBuilder``
- ``MarkupTag``
- ``MarkupAttribute``
- ``PublicationCompression``
