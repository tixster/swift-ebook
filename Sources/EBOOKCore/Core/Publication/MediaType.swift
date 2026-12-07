package enum MediaType {
    package static let epub = "application/epub+zip"
    package static let opf = "application/oebps-package+xml"
    package static let xhtml = "application/xhtml+xml"
    package static let xml = "application/xml"
    package static let ncx = "application/x-dtbncx+xml"
    package static let legacyOEB = "text/x-oeb1-document"
    package static let dtbook = "application/x-dtbook+xml"
    package static let css = "text/css"
    package static let smil = "application/smil+xml"
    package static let mp3 = "audio/mpeg"
    package static let mp4Audio = "audio/mp4"
    package static let oggAudio = "audio/ogg"
    package static let svg = "image/svg+xml"
    package static let png = "image/png"
    package static let imagePrefix = "image/"

    package static let trueType = "font/ttf"
    package static let legacyOpenType = "application/vnd.ms-opentype"
    package static let fonts: Set<String> = [
        trueType, "font/otf", "font/collection", "font/woff", "font/woff2",
        legacyOpenType, "application/font-sfnt", "application/x-font-ttf", "application/x-font-opentype",
        "application/font-woff", "application/x-font-woff", "application/font-woff2",
    ]
}
