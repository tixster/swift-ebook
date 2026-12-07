import EBOOKCore

struct EPUBRenditionMarkup {
    typealias Rendition = EPUB.Rendition
    typealias Diagnostic = EPUB.Diagnostic
    typealias PagePlacement = EPUB.PagePlacement
    typealias Direction = EPUB.PageProgressionDirection

    private static let vocabulary = "http://www.idpf.org/vocab/rendition/#"
    private let prefixes: EPUBVocabularyPrefixes

    init(prefixAttribute: String? = nil) {
        self.prefixes = EPUBVocabularyPrefixes(
            reserved: "rendition",
            vocabulary: Self.vocabulary,
            attribute: prefixAttribute
        )
    }

    static func metadata(for rendition: Rendition) -> String {
        fields(of: rendition).map { name, value in "<meta property=\"rendition:\(name)\">\(value)</meta>" }.joined()
    }

    static func spineProperties(for rendition: Rendition, placement: PagePlacement?) -> [String] {
        var properties = fields(of: rendition).map { name, value in "rendition:\(name)-\(value)" }
        if let placement { properties.append("rendition:page-spread-\(placement.rawValue)") }
        return properties
    }

    private static func fields(of rendition: Rendition) -> [(String, String)] {
        [
            ("layout", rendition.layout?.rawValue), ("orientation", rendition.orientation?.rawValue),
            ("spread", rendition.spread?.rawValue),
        ]
        .compactMap { name, value in value.map { (name, $0) } }
    }

    func readMetadata(_ elements: [PublicationXML.Element], diagnostics: inout [Diagnostic]) -> Rendition {
        var fields: [String: [String]] = [:]
        for element in elements {
            guard let property = element.attributes["property"], let name = prefixes.localName(of: property),
                ["layout", "orientation", "spread"].contains(name)
            else { continue }
            let context = "metadata/rendition:\(name)"
            guard element.attributes["refines"] == nil, element.elements.isEmpty else {
                diagnostics.append(Diagnostic(code: .invalidRendition, context: context))
                continue
            }
            let value = element.text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
            fields[name, default: []].append(value)
        }
        return readFields(fields, context: "metadata", diagnostics: &diagnostics)
    }

    func readDirection(_ value: String?, diagnostics: inout [Diagnostic]) -> Direction? {
        guard let value else { return nil }
        let direction = Direction(rawValue: value)
        if direction == nil {
            diagnostics.append(Diagnostic(code: .invalidRendition, context: "spine/@page-progression-direction"))
        }
        return direction
    }

    func readSpineItem(
        properties: [String],
        resourceID: String,
        diagnostics: inout [Diagnostic]
    ) -> (rendition: Rendition, placement: PagePlacement?) {
        let context = "spine/\(resourceID)"
        var fields: [String: [String]] = [:]
        var placements: [String] = []
        for property in properties {
            if property == "page-spread-left" || property == "page-spread-right" {
                placements.append(String(property.dropFirst("page-spread-".count)))
                continue
            }
            guard let name = prefixes.localName(of: property) else { continue }
            if name.hasPrefix("page-spread-") {
                placements.append(String(name.dropFirst("page-spread-".count)))
                continue
            }
            let parts = name.split(separator: "-", maxSplits: 1, omittingEmptySubsequences: false)
            if parts.count == 2 && ["layout", "orientation", "spread"].contains(parts[0]) {
                fields[String(parts[0]), default: []].append(String(parts[1]))
            }
        }
        let rendition = readFields(fields, context: context, diagnostics: &diagnostics)
        // A left/right declaration can be present in both vocabularies for compatibility.
        let uniquePlacements = placements.reduce(into: [String]()) { choices, value in
            if !choices.contains(value) { choices.append(value) }
        }
        let placement =
            read(uniquePlacements, at: "\(context)/page-spread", diagnostics: &diagnostics) as PagePlacement?
        return (rendition, placement)
    }

    private func readFields(
        _ fields: [String: [String]],
        context: String,
        diagnostics: inout [Diagnostic]
    ) -> Rendition {
        Rendition(
            layout: read(fields["layout", default: []], at: "\(context)/rendition:layout", diagnostics: &diagnostics),
            orientation: read(
                fields["orientation", default: []],
                at: "\(context)/rendition:orientation",
                diagnostics: &diagnostics
            ),
            spread: read(fields["spread", default: []], at: "\(context)/rendition:spread", diagnostics: &diagnostics)
        )
    }

    private func read<T: RawRepresentable>(
        _ values: [String],
        at context: String,
        diagnostics: inout [Diagnostic]
    ) -> T?
    where T.RawValue == String {
        let settings = values.compactMap(T.init(rawValue:))
        if settings.count != values.count { diagnostics.append(Diagnostic(code: .invalidRendition, context: context)) }
        if values.count > 1 { diagnostics.append(Diagnostic(code: .conflictingRendition, context: context)) }
        return settings.first
    }
}
