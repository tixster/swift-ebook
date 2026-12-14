public import EBOOKCore

#if canImport(FoundationEssentials)
    public import FoundationEssentials
    #if canImport(ImageIO) && canImport(CoreGraphics)
        internal import Foundation
    #elseif os(Linux)
        import class Foundation.FileManager
    #endif
#else
    public import Foundation
#endif

#if canImport(ImageIO) && canImport(CoreGraphics)
    import CoreGraphics
    import ImageIO
#endif

extension EBOOK {
    public enum ImageFormat: Sendable { case original, jpeg, png }
    public enum ImageBackend: Sendable {
        case automatic
        #if os(macOS) || os(Linux)
            case imageMagick(URL)
        #endif
    }

    /// Resize static JPEG and PNG resources once per file. Re-encoding strips EXIF.
    /// The original book and the references to each resource ID are preserved.
    public func optimizingImages(
        maxWidth: Int,
        maxHeight: Int,
        quality: Double = 0.85,
        format: ImageFormat = .original,
        backend: ImageBackend = .automatic
    ) throws -> Self {
        guard maxWidth > 0, maxHeight > 0, (0...1).contains(quality) else { throw MediaError.invalidOptions }
        var result = try resolvingResources()
        try result.validateOptimizationInputs()
        var occupied = Set(result.documents.map { $0.path.lowercased() })
        for resource in result.resources {
            if case let .file(path, _) = resource.source { occupied.insert(path.lowercased()) }
        }
        var moves: [String: String] = [:]
        for index in result.resources.indices {
            let item = result.resources[index]
            guard [.jpeg, .png].contains(item.mediaType), case let .file(path, bytes) = item.source else { continue }
            guard let info = ImageInfo(data: bytes), info.mediaType == item.mediaType else {
                throw Failure.invalidResource(item.id)
            }
            if info.isAnimated == true { continue }
            let type: MediaType =
                switch format {
                case .original: item.mediaType
                case .jpeg: .jpeg
                case .png: .png
                }
            let raster = Raster(info: info, data: bytes, backend: backend)
            let output = try raster.encode(type: type, width: maxWidth, height: maxHeight, quality: quality)
            guard let encoded = ImageInfo(data: output), encoded.mediaType == type,
                encoded.width <= maxWidth, encoded.height <= maxHeight
            else { throw Failure.invalidResource(item.id) }
            if type != item.mediaType {
                let file = path.split(separator: "/").last ?? ""
                let stem = file.lastIndex(of: ".").map { String(path[..<$0]) } ?? path
                let ext = type == .jpeg ? ".jpg" : ".png"
                var candidate = stem + ext
                var n = 1
                while !occupied.insert(candidate.lowercased()).inserted {
                    n += 1
                    candidate = stem + "-\(n)" + ext
                }
                moves[path] = candidate
            }
            result.resources[index].mediaType = type
            result.resources[index].source = .file(path: path, data: output)
        }
        if !moves.isEmpty, let blocker = result.referenceBlockers().first {
            throw ChapterEditError.unsupportedMarkup(blocker)
        }
        result.relocateFiles(moves)
        return result
    }

    /// Split landscape scans before adding them to an illustration chapter. Preserve all columns on odd widths.
    public static func splittingSpreads(
        _ images: [Data],
        minimumAspectRatio: Double = 1.25,
        direction: BookDirection = .leftToRight,
        backend: ImageBackend = .automatic
    ) throws -> [Data] {
        guard minimumAspectRatio.isFinite, minimumAspectRatio > 1 else { throw MediaError.invalidOptions }
        return try images.flatMap { data -> [Data] in
            guard let info = ImageInfo(data: data) else { throw MediaError.invalidImage }
            guard Double(info.width) / Double(info.height) >= minimumAspectRatio else { return [data] }
            guard [.png, .jpeg].contains(info.mediaType), info.isAnimated != true else {
                throw MediaError.unsupportedImage
            }
            let raster = Raster(info: info, data: data, backend: backend)
            return try (direction == .rightToLeft ? [true, false] : [false, true]).map { right in
                try raster.encode(
                    type: info.mediaType,
                    width: info.width,
                    height: info.height,
                    quality: 0.95,
                    right: right
                )
            }
        }
    }

    private struct Raster {
        let info: ImageInfo
        let data: Data
        let backend: ImageBackend

        func encode(type: MediaType, width: Int, height: Int, quality: Double, right: Bool? = nil) throws -> Data {
            switch backend {
            #if os(macOS) || os(Linux)
                case let .imageMagick(url):
                    return try convert(url, type: type, width: width, height: height, quality: quality, right: right)
            #endif
            case .automatic:
                #if canImport(ImageIO) && canImport(CoreGraphics)
                    return try imageIO(type: type, width: width, height: height, quality: quality, right: right)
                #elseif os(Linux)
                    let url = ["/usr/bin/magick", "/usr/bin/convert"].first {
                        FileManager.default.isExecutableFile(atPath: $0)
                    }
                    guard let url else { throw MediaError.missingBackend }
                    return try convert(
                        URL(fileURLWithPath: url),
                        type: type,
                        width: width,
                        height: height,
                        quality: quality,
                        right: right
                    )
                #else
                    throw MediaError.missingBackend
                #endif
            }
        }

        #if os(macOS) || os(Linux)
            func convert(
                _ executable: URL,
                type: MediaType,
                width: Int,
                height: Int,
                quality: Double,
                right: Bool?
            ) throws -> Data {
                try EBOOK.mediaTool(executable, input: data) { input, output in
                    let source = info.mediaType == .png ? "png:" : "jpeg:"
                    let destination = type == .png ? "png:" : "jpeg:"
                    var args = [source + input.path + "[0]", "-auto-orient"]
                    if let right {
                        let middle = info.width / 2
                        let span = right ? info.width - middle : middle
                        args += ["-crop", "\(span)x\(info.height)+\(right ? middle : 0)+0", "+repage"]
                    } else {
                        args += ["-resize", "\(width)x\(height)>"]
                    }
                    if type == .jpeg {
                        args += [
                            "-background", "white", "-alpha", "remove", "-quality",
                            String(Int((quality * 100).rounded())),
                        ]
                    }
                    return args + ["-strip", destination + output.path]
                }
            }
        #endif

        #if canImport(ImageIO) && canImport(CoreGraphics)
            func imageIO(type: MediaType, width: Int, height: Int, quality: Double, right: Bool?) throws -> Data {
                guard let source = CGImageSourceCreateWithData(data as CFData, nil),
                    CGImageSourceGetCount(source) == 1
                else { throw MediaError.invalidImage }
                let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
                let rotated = (properties?[kCGImagePropertyOrientation] as? Int ?? 1) >= 5
                let (w, h) = rotated ? (info.height, info.width) : (info.width, info.height)
                let scale = min(1, Double(width) / Double(w), Double(height) / Double(h))
                let options: [CFString: Any] = [
                    kCGImageSourceCreateThumbnailFromImageAlways: true,
                    kCGImageSourceCreateThumbnailWithTransform: true,
                    kCGImageSourceThumbnailMaxPixelSize: max(1, Int(Double(max(w, h)) * scale)),
                ]
                guard var image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
                    throw MediaError.invalidImage
                }
                if let right {
                    let middle = image.width / 2
                    let region = CGRect(
                        x: right ? middle : 0,
                        y: 0,
                        width: right ? image.width - middle : middle,
                        height: image.height
                    )
                    guard let part = image.cropping(to: region) else { throw MediaError.invalidImage }
                    image = part
                }
                let buffer = NSMutableData()
                let uti = type == .png ? "public.png" : "public.jpeg"
                guard let destination = CGImageDestinationCreateWithData(buffer, uti as CFString, 1, nil) else {
                    throw MediaError.invalidImage
                }
                let settings: [CFString: Any] =
                    type == .jpeg
                    ? [
                        kCGImageDestinationLossyCompressionQuality: quality,
                        kCGImageDestinationBackgroundColor: CGColor(gray: 1, alpha: 1),
                    ] : [:]
                CGImageDestinationAddImage(destination, image, settings as CFDictionary)
                guard CGImageDestinationFinalize(destination) else { throw MediaError.invalidImage }
                return buffer as Data
            }
        #endif
    }
}
