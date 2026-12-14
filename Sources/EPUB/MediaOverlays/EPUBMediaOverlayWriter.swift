import EBOOKCore

#if canImport(FoundationEssentials)
    import FoundationEssentials
#else
    import Foundation
#endif

enum EPUBMediaOverlayWriter {
    typealias Asset = EPUB.Asset
    typealias Overlay = EPUB.MediaOverlay
    typealias Metadata = EPUB.MediaOverlayMetadata
    typealias Diagnostic = EPUB.Diagnostic

    static func prepare(
        assets: [Asset],
        overlays: [Overlay],
        metadata: Metadata
    ) throws -> (assets: [Asset], metadata: Metadata) {
        guard !overlays.isEmpty || metadata != Metadata() else { return (assets, metadata) }
        var byID: [String: Asset] = [:]
        for asset in assets {
            guard byID.updateValue(asset, forKey: asset.id) == nil else {
                throw EPUB.CreationError.duplicateIdentifier(asset.id)
            }
        }
        var durations = metadata.overlayDurations
        let generated = try overlays.map { overlay in
            var writer = DocumentWriter(overlay: overlay, assets: byID)
            let document = try writer.markup()
            for id in writer.contentIDs.sorted() {
                guard let content = byID[id], content.mediaOverlayID == nil || content.mediaOverlayID == overlay.id
                else {
                    throw EPUB.Failure.invalidBook([Diagnostic(code: .invalidMediaOverlayAssociation, context: id)])
                }
                byID[id] = Asset(
                    id: content.id,
                    mediaType: content.mediaType,
                    source: content.source,
                    properties: content.properties,
                    fallbackID: content.fallbackID,
                    fallbackStyleID: content.fallbackStyleID,
                    requiredNamespace: content.requiredNamespace,
                    requiredModules: content.requiredModules,
                    mediaOverlayID: overlay.id,
                    obfuscateFont: content.obfuscateFont
                )
            }
            if durations[overlay.id] == nil { durations[overlay.id] = writer.duration }
            return Asset(
                id: overlay.id,
                mediaType: .smil,
                source: .file(path: overlay.path, data: try PublicationXML.encode(document)),
                properties: writer.hasRemoteAudio ? ["remote-resources"] : []
            )
        }
        let total =
            metadata.duration
            ?? (durations.isEmpty ? nil : durations.sorted { $0.key < $1.key }.reduce(0) { $0 + $1.value })
        if let total, EPUBSMILClock.valid(total) == nil {
            throw EPUB.Failure.invalidBook([
                Diagnostic(code: .invalidMediaOverlayDuration, context: "media:duration")
            ])
        }
        if let invalid = durations.keys.sorted().first(where: { durations[$0].flatMap(EPUBSMILClock.valid) == nil }) {
            throw EPUB.Failure.invalidBook([Diagnostic(code: .invalidMediaOverlayDuration, context: invalid)])
        }
        return (
            assets.map { byID[$0.id] ?? $0 } + generated,
            Metadata(
                duration: total,
                overlayDurations: durations,
                narrators: metadata.narrators,
                activeClass: metadata.activeClass,
                playbackActiveClass: metadata.playbackActiveClass
            )
        )
    }

    private struct DocumentWriter {
        let overlay: Overlay
        let assets: [String: Asset]
        private(set) var contentIDs: Set<String> = []
        private(set) var hasRemoteAudio = false
        private(set) var duration: Double? = 0

        mutating func markup() throws -> String {
            let body = try container(
                "body",
                nodes: overlay.nodes,
                id: overlay.bodyID,
                types: overlay.bodyTypes,
                text: overlay.bodyText
            )
            var attributes = [
                "version": "3.0", "xmlns": EPUBMediaOverlayReader.smilNamespace,
                "xmlns:epub": EPUBMediaOverlayReader.epubNamespace,
            ]
            attributes[.id] = overlay.rootID
            attributes[.epubPrefix] = overlay.vocabularyPrefixes
            return try RichTextXML.element("smil", attributes: attributes, content: body)
        }

        private mutating func container(
            _ tag: String,
            nodes: [Overlay.Node],
            id: String?,
            types: [String],
            text: Overlay.TextTarget?
        ) throws -> String {
            var attributes = Self.attributes(id: id, types: types)
            if let text { attributes[.epubTextref] = try textReference(text) }
            let children = try nodes.map { node in
                switch node {
                case let .sequence(sequence):
                    try container(
                        "seq",
                        nodes: sequence.nodes,
                        id: sequence.id,
                        types: sequence.types,
                        text: sequence.text
                    )
                case let .segment(segment):
                    try self.segment(segment)
                }
            }.joined()
            return try RichTextXML.element(tag, attributes: attributes, content: children)
        }

        private mutating func segment(_ segment: Overlay.Segment) throws -> String {
            var attributes = [MarkupAttribute.src.rawValue: try textReference(segment.text)]
            attributes[.id] = segment.textID
            let text = try RichTextXML.element("text", attributes: attributes, content: nil)
            let audio = try segment.audio.map { try audioMarkup($0) } ?? ""
            return try RichTextXML.element(
                "par",
                attributes: Self.attributes(id: segment.id, types: segment.types),
                content: text + audio
            )
        }

        private mutating func textReference(_ target: Overlay.TextTarget) throws -> String {
            guard let asset = assets[target.resourceID], EPUBMediaOverlayPackage.isContentDocument(asset.mediaType.rawValue),
                case let .file(path, _) = asset.source
            else {
                throw EPUB.Failure.invalidBook([
                    Diagnostic(code: .invalidMediaOverlayReference, context: target.resourceID)
                ])
            }
            contentIDs.insert(target.resourceID)
            return EPUBArchive.href(for: path, relativeTo: overlay.path) + (target.fragment.map(fragmentHref) ?? "")
        }

        private mutating func audioMarkup(_ clip: Overlay.AudioClip) throws -> String {
            guard let asset = assets[clip.resourceID], EPUBMediaOverlayPackage.isAudio(asset.mediaType.rawValue) else {
                throw EPUB.Failure.invalidBook([
                    Diagnostic(code: .invalidMediaOverlayReference, context: clip.resourceID)
                ])
            }
            let start = clip.clipBegin ?? 0
            guard EPUBSMILClock.valid(start) != nil, clip.clipEnd.map({ $0.isFinite && $0 > start }) ?? true else {
                throw EPUB.Failure.invalidBook([
                    Diagnostic(code: .invalidMediaOverlayClock, context: clip.resourceID)
                ])
            }
            let href: String
            switch asset.source {
            case let .file(path, _):
                href = EPUBArchive.href(for: path, relativeTo: overlay.path)
                if clip.clipEnd == nil { duration = nil }
            case let .remote(url):
                href = url
                hasRemoteAudio = true
            }
            if let current = duration, let end = clip.clipEnd { duration = current + (end - start) }
            var attributes = [MarkupAttribute.src.rawValue: href]
            attributes[.id] = clip.id
            attributes[.clipBegin] = clip.clipBegin.map(EPUBSMILClock.format)
            attributes[.clipEnd] = clip.clipEnd.map(EPUBSMILClock.format)
            return try RichTextXML.element(.audio, attributes: attributes, content: nil)
        }

        private static func attributes(id: String?, types: [String]) -> [String: String] {
            var attributes = id.map { [MarkupAttribute.id.rawValue: $0] } ?? [:]
            if !types.isEmpty { attributes[.epubType] = types.joined(separator: " ") }
            return attributes
        }
    }
}
