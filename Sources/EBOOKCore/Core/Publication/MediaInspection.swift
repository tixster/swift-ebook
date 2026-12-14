#if canImport(FoundationEssentials)
    public import FoundationEssentials
#else
    public import Foundation
#endif

extension PublicationMediaType {
    public var isVector: Bool { normalized == Self.svg.rawValue }
    public var isRaster: Bool {
        let type = Self(rawValue: normalized)
        return [.jpeg, .png, .gif, .bmp, .tiff, .webp, .avif, .heic, .heif].contains(type)
    }

    /// Looks up a common filename extension with or without a leading dot.
    public init?(fileExtension value: String) {
        let ext = value.lowercased().drop(while: { $0 == "." })
        switch ext {
        case "jpeg", "jpe": self = .jpeg
        case "tif": self = .tiff
        case "htm": self = .html
        case "mjs": self = .javascript
        case "oga": self = .oggAudio
        case "apng": self = .png
        default:
            guard let type = Self.known.first(where: { $0.fileExtension == String(ext) }) else { return nil }
            self = type
        }
    }

    private static let known: [Self] = [
        .png, .jpeg, .gif, .svg, .webp, .avif, .bmp, .tiff, .heic, .heif, .trueType, .openType, .woff, .woff2,
        .css, .mp3, .mp4Audio, .oggAudio, .wav, .aac, .flac, .mp4Video, .webmVideo, .oggVideo, .pdf, .plainText,
        .html, .javascript, .xhtml, .xml, .ncx, .smil,
    ]

    /// Signature hint only. Unknown and ambiguous containers may return nil.
    public static func detect(from data: Data) -> Self? {
        let bytes = Array(data.prefix(32))
        func matches(_ text: String, at offset: Int = 0) -> Bool { bytes.dropFirst(offset).starts(with: text.utf8) }
        if bytes.starts(with: [137, 80, 78, 71, 13, 10, 26, 10]) { return .png }
        if bytes.starts(with: [255, 216, 255]) { return .jpeg }
        if matches("GIF87a") || matches("GIF89a") { return .gif }
        if matches("BM") { return .bmp }
        if bytes.starts(with: [73, 73, 42, 0]) || bytes.starts(with: [77, 77, 0, 42]) { return .tiff }
        if matches("RIFF") {
            if matches("WEBP", at: 8) { return .webp }
            if matches("WAVE", at: 8) { return .wav }
        }
        if matches("ftyp", at: 4) {
            switch String(decoding: bytes.dropFirst(8).prefix(4), as: UTF8.self) {
            case "avif", "avis": return .avif
            case "heic", "heix": return .heic
            case "mif1", "msf1": return .heif
            case "M4A ": return .mp4Audio
            case "mp41", "mp42", "M4V ": return .mp4Video
            default: break
            }
        }
        if matches("OggS"), bytes.count > 26 {
            let packet = data.dropFirst(27 + Int(bytes[26]))
            if packet.starts(with: "OpusHead".utf8) || packet.starts(with: [1] + "vorbis".utf8) { return .oggAudio }
            if packet.starts(with: [128] + "theora".utf8) { return .oggVideo }
        }
        if bytes.starts(with: [0x1A, 0x45, 0xDF, 0xA3]),
            data.prefix(256).range(of: Data([0x42, 0x82, 0x84] + "webm".utf8)) != nil
        {
            return .webmVideo
        }
        if bytes.count >= 4, bytes[0] == 0xFF {
            if bytes[1] & 0xF6 == 0xF0, (bytes[2] >> 2) & 0x0F < 13 { return .aac }
            if bytes[1] & 0xE6 == 0xE2, bytes[1] & 0x18 != 0x08,
                bytes[2] & 0xF0 != 0xF0, bytes[2] & 0x0C != 0x0C
            {
                return .mp3
            }
        }
        if matches("wOFF") { return .woff }
        if matches("wOF2") { return .woff2 }
        if matches("OTTO") { return .openType }
        if bytes.starts(with: [0, 1, 0, 0]) { return .trueType }
        if matches("%PDF-") { return .pdf }
        if matches("ID3") { return .mp3 }
        if matches("fLaC") { return .flac }
        if bytes.contains(60), let root = try? PublicationXML(data: Data(data.prefix(8192)), scope: .root).root {
            if root.localName == "svg" { return .svg }
            if root.matches("html", in: XMLNamespace.xhtml) { return .xhtml }
            if root.localName.lowercased() == "html" && root.namespace == nil { return .html }
            return .xml
        }
        return nil
    }
}

/// Encoded pixel dimensions, before any orientation transform. No bitmap is decoded.
public struct ImageInfo: Sendable, Equatable {
    public let mediaType: PublicationMediaType
    public let width: Int
    public let height: Int
    /// Nil if the inspected headers do not establish animation status.
    public let isAnimated: Bool?

    public init?(data: Data) {
        guard let type = PublicationMediaType.detect(from: data) else { return nil }
        let bytes = data[data.startIndex...]
        func byte(_ i: Int) -> Int { Int(bytes[bytes.startIndex + i]) }
        func be(_ i: Int, _ n: Int) -> Int { (i..<(i + n)).reduce(0) { $0 << 8 | byte($1) } }
        func le(_ i: Int, _ n: Int) -> Int { (i..<(i + n)).reversed().reduce(0) { $0 << 8 | byte($1) } }
        let size = data.count
        var w = 0
        var h = 0
        var animated: Bool?
        switch type {
        case .png where size >= 24 && be(12, 4) == 0x4948_4452:
            w = be(16, 4)
            h = be(20, 4)
            var i = 8
            while i <= size - 12 {
                let length = be(i, 4)
                guard length >= 0, length <= size - i - 12 else { break }
                let tag = be(i + 4, 4)
                if tag == 0x6163_544C && length == 8 {
                    animated = be(i + 8, 4) > 1
                    break
                }
                if tag == 0x4944_4154 {
                    animated = false
                    break
                }
                i += 12 + length
            }
        case .gif where size >= 13:
            w = le(6, 2)
            h = le(8, 2)
            func palette(_ offset: Int) -> Int { byte(offset) & 128 == 0 ? 0 : 6 << (byte(offset) & 7) }
            var i = 13 + palette(10)
            var frames = 0
            scan: while i < size {
                switch byte(i) {
                case 0x3B:
                    animated = frames > 1
                    break scan
                case 0x21: i += 2
                case 0x2C where i <= size - 11:
                    i += 11 + palette(i + 9)
                    frames += 1
                    if frames > 1 {
                        animated = true
                        break scan
                    }
                default: break scan
                }
                while i < size {
                    let count = byte(i)
                    i += 1 + count
                    if count == 0 { break }
                }
            }
        case .jpeg:
            var i = 2
            while i < size && byte(i) == 255 {
                while i < size && byte(i) == 255 { i += 1 }
                guard i <= size - 3 else { break }
                let marker = byte(i)
                if marker == 0xDA || marker == 0xD9 { break }
                i += 1
                let length = be(i, 2)
                guard length >= 2, length <= size - i else { break }
                if (0xC0...0xCF).contains(marker), ![0xC4, 0xC8, 0xCC].contains(marker), length >= 7 {
                    h = be(i + 3, 2)
                    w = be(i + 5, 2)
                    animated = false
                    break
                }
                i += length
            }
        case .webp where size >= 25:
            switch be(12, 4) {
            case 0x5650_3858 where size >= 30:
                animated = byte(20) & 2 != 0
                w = le(24, 3) + 1
                h = le(27, 3) + 1
            case 0x5650_384C where byte(20) == 47:
                w = (le(21, 2) & 0x3FFF) + 1
                h = (le(22, 3) >> 6 & 0x3FFF) + 1
                animated = false
            case 0x5650_3820 where size >= 30 && be(23, 3) == 0x9D012A:
                w = le(26, 2) & 0x3FFF
                h = le(28, 2) & 0x3FFF
                animated = false
            default: break
            }
        default: return nil
        }
        guard w > 0, h > 0 else { return nil }
        mediaType = type
        width = w
        height = h
        isAnimated = animated
    }
}

extension PublicationResource {
    public func imageInfo() throws -> ImageInfo? { try ImageInfo(data: data()) }
}
