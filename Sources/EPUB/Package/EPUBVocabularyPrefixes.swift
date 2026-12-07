enum EPUBManifestProperty {
    static let navigation = "nav"
    static let coverImage = "cover-image"
}

enum EPUBNavigationType {
    static let contents = "toc"
    static let pages = "page-list"
    static let landmarks = "landmarks"
}

struct EPUBVocabularyPrefixes {
    private let prefixes: Set<String>

    init(reserved: String, vocabulary: String, attribute: String?) {
        var prefixes: Set<String> = [reserved]
        let tokens = attribute?.split(whereSeparator: \.isWhitespace) ?? []
        for index in stride(from: 0, to: max(0, tokens.count - 1), by: 2) where tokens[index].hasSuffix(":") {
            let prefix = String(tokens[index].dropLast())
            if tokens[index + 1] == vocabulary {
                prefixes.insert(prefix)
            } else {
                prefixes.remove(prefix)
            }
        }
        self.prefixes = prefixes
    }

    func localName(of property: String) -> String? {
        let parts = property.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false)
        guard parts.count == 2, prefixes.contains(String(parts[0])) else { return nil }
        return String(parts[1])
    }
}
