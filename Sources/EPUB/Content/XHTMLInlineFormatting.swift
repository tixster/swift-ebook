public import EBOOKCore

extension RichText.Inline {
    /// Formatting declared by this element's tag and explicit inline CSS.
    public var declaredFormatting: Set<Formatting> {
        var formatting = self.formatting
        var prioritized: Set<String> = []
        for declaration in attributes["style", default: ""].lowercased().split(separator: ";") {
            let parts = declaration.split(separator: ":", maxSplits: 1)
            guard parts.count == 2 else { continue }
            var property = parts[0].split(whereSeparator: \.isWhitespace).joined(separator: " ")
            if property == "text-decoration-line" { property = "text-decoration" }
            let value = parts[1].split(separator: "!", maxSplits: 1)
            guard let first = value.first else { continue }
            let important = value.count == 2 && value[1].filter { !$0.isWhitespace } == "important"
            guard important || !prioritized.contains(property) else { continue }
            if important { prioritized.insert(property) }

            let tokens = first.split(whereSeparator: \.isWhitespace)
            switch property {
            case "font-weight":
                let weight = tokens.count == 1 ? tokens.first.flatMap { Int($0) } : nil
                if tokens == ["bold"] || (weight ?? 0) >= 700 {
                    formatting.insert(.bold)
                } else if tokens == ["normal"] || weight != nil {
                    formatting.remove(.bold)
                }
            case "font-style":
                if tokens.first == "italic" || tokens.first == "oblique" { formatting.insert(.italic) }
                if tokens == ["normal"] { formatting.remove(.italic) }
            case "text-decoration":
                if tokens.contains("none") || tokens.contains("underline") || tokens.contains("line-through")
                    || tokens.contains("overline")
                {
                    formatting.subtract([.underline, .strikethrough])
                    if tokens.contains("underline") { formatting.insert(.underline) }
                    if tokens.contains("line-through") { formatting.insert(.strikethrough) }
                }
            default: break
            }
        }
        return formatting
    }
}
