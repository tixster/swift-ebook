import EBOOKCore

import struct Foundation.CharacterSet

enum EPUBMediaOverlayPackage {
    typealias Metadata = EPUB.MediaOverlayMetadata
    typealias Diagnostic = EPUB.Diagnostic
    private static let prefixURL = "http://www.idpf.org/epub/vocab/overlays/#"

    static func read(
        elements: [PublicationXML.Element],
        prefixAttribute: String?,
        resources: [EPUB.Resource],
        byID: [String: EPUB.Resource],
        diagnostics: inout [Diagnostic]
    ) -> Metadata {
        let overlays = resources.filter { $0.mediaType == MediaType.smil }
        for resource in resources {
            guard let overlayID = resource.mediaOverlayID else { continue }
            guard isContentDocument(resource.mediaType), case .archive = resource.location,
                let overlay = byID[overlayID], overlay.mediaType == MediaType.smil, case .archive = overlay.location
            else {
                diagnostics.append(.init(code: .invalidMediaOverlayAssociation, context: resource.id))
                continue
            }
        }

        let prefixes = EPUBVocabularyPrefixes(reserved: "media", vocabulary: prefixURL, attribute: prefixAttribute)
        var duration: Double?
        var durations: [String: Double] = [:]
        var narrators: [String] = []
        var classes: [String: String] = [:]
        var seenDurations: Set<String> = []
        for element in elements {
            guard let property = element.attributes["property"], let term = prefixes.localName(of: property) else {
                continue
            }
            let refines = element.attributes["refines"]
            switch term {
            case "duration":
                let context = refines ?? "media:duration"
                let target = refines.flatMap { $0.hasPrefix("#") ? String($0.dropFirst()) : nil }
                guard seenDurations.insert(context).inserted, element.elements.isEmpty,
                    let seconds = EPUBSMILClock.parse(element.text),
                    refines == nil || target.flatMap({ byID[$0]?.mediaType }) == MediaType.smil
                else {
                    diagnostics.append(.init(code: .invalidMediaOverlayDuration, context: context))
                    continue
                }
                if let target { durations[target] = seconds } else { duration = seconds }
            case "active-class", "playback-active-class", "narrator":
                guard refines == nil, element.elements.isEmpty, classes[term] == nil else {
                    diagnostics.append(.init(code: .invalidMediaOverlayMetadata, context: "media:" + term))
                    continue
                }
                if term == "narrator" { narrators.append(element.text) } else { classes[term] = element.text }
            default: break
            }
        }
        if !overlays.isEmpty, !seenDurations.contains("media:duration") {
            diagnostics.append(.init(code: .missingMediaOverlayDuration, context: "media:duration"))
        }
        for overlay in overlays where !seenDurations.contains("#" + overlay.id) {
            diagnostics.append(.init(code: .missingMediaOverlayDuration, context: overlay.id))
        }
        return Metadata(
            duration: duration,
            overlayDurations: durations,
            narrators: narrators,
            activeClass: classes["active-class"],
            playbackActiveClass: classes["playback-active-class"]
        )
    }

    static func markup(for metadata: Metadata) throws -> String {
        var elements: [String] = []
        func add(_ property: String, _ value: String, refines: String? = nil) throws {
            var attributes = ["property": "media:" + property]
            attributes["refines"] = refines
            elements.append(
                try RichTextXML.element("meta", attributes: attributes, content: PublicationXML.escape(value))
            )
        }
        if let duration = metadata.duration { try add("duration", EPUBSMILClock.format(duration)) }
        for (id, duration) in metadata.overlayDurations.sorted(by: { $0.key < $1.key }) {
            try add("duration", EPUBSMILClock.format(duration), refines: "#" + id)
        }
        for narrator in metadata.narrators { try add("narrator", narrator) }
        if let cssClass = metadata.activeClass { try add("active-class", cssClass) }
        if let cssClass = metadata.playbackActiveClass { try add("playback-active-class", cssClass) }
        return elements.joined()
    }

    static func isContentDocument(_ mediaType: String) -> Bool {
        mediaType == MediaType.xhtml || mediaType == MediaType.svg
    }

    static func isAudio(_ mediaType: String) -> Bool {
        let type = mediaType.lowercased()
        if type == MediaType.mp3 || type == MediaType.mp4Audio { return true }
        let parts = type.split(separator: ";", omittingEmptySubsequences: false)
        guard parts.count == 2, parts[0].trimmingCharacters(in: .whitespacesAndNewlines) == MediaType.oggAudio else {
            return false
        }
        let parameter = parts[1].split(separator: "=", maxSplits: 1).map {
            $0.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return parameter == ["codecs", "opus"] || parameter == ["codecs", "\"opus\""]
    }
}
