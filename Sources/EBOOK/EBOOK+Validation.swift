import EBOOKCore
import Foundation

extension EBOOK {
    public struct ValidationIssue: Equatable, Sendable {
        public enum Severity: String, Sendable { case error, warning }
        public enum Code: String, Sendable {
            case metadata, missingChapters, duplicateID, invalidID, duplicatePath, invalidPath, missingCover
            case emptyChapter, duplicateChapter, duplicateParagraph, headingLevel, missingAlt
            case brokenLink, missingImage, orphanNote, missingTitle
        }
        public let severity: Severity
        public let code: Code
        public let documentID: String?
        public let message: String
    }

    public struct ValidationReport: Sendable {
        public let issues: [ValidationIssue]
        public var isValid: Bool { !issues.contains { $0.severity == .error } }
    }

    /// Structural and editorial checks on the editable book, independent of output profile.
    public func validate() -> ValidationReport {
        var issues: [ValidationIssue] = []
        func report(
            _ code: ValidationIssue.Code,
            _ message: String,
            _ id: String? = nil,
            _ severity: ValidationIssue.Severity = .error
        ) {
            issues.append(.init(severity: severity, code: code, documentID: id, message: message))
        }
        func blank(_ text: String?) -> Bool { text?.allSatisfy(\.isWhitespace) ?? true }
        if blank(metadata.title) { report(.metadata, "Missing book title") }
        if blank(metadata.language) { report(.metadata, "Missing language") }
        if chapters.isEmpty { report(.missingChapters, "No linear chapters") }
        if let coverResourceID, !resources.contains(where: { $0.id == coverResourceID && $0.mediaType.isImage }) {
            report(.missingCover, coverResourceID)
        }
        var ids = Set<String>()
        var paths = Set<String>()
        var folded = Set<String>()
        var anchors: [String: Set<String>] = [:]
        var notes: [(String, String, String)] = []
        var referenced: [String: Set<String>] = [:]
        var texts: [String: String] = [:]
        func register(_ id: String, _ path: String?) {
            if !PublicationXML.isNCName(id) { report(.invalidID, id) }
            if !ids.insert(id).inserted { report(.duplicateID, id) }
            guard let path else { return }
            if !Self.isLocalFilePath(path) { report(.invalidPath, path) }
            if !folded.insert(path.lowercased()).inserted { report(.duplicatePath, path) }
            paths.insert(path)
        }
        for resource in resources {
            if case let .file(path, _) = resource.source {
                register(resource.id, path)
            } else {
                register(resource.id, nil)
            }
        }
        for doc in documents {
            register(doc.id, doc.path)
            anchors[doc.path] = []
            let text = DocumentText(doc.root)
            if doc.readingOrder == .linear {
                if blank(doc.title) { report(.missingTitle, "Missing chapter title", doc.id, .warning) }
                if text.value.isEmpty && text.illustrations == 0 { report(.emptyChapter, doc.title, doc.id, .warning) }
                if !text.value.isEmpty && text.illustrations == 0 {
                    if let other = texts.updateValue(doc.id, forKey: text.value) {
                        report(.duplicateChapter, "Same text as " + other, doc.id, .warning)
                    }
                }
            }
            var level = 0
            var paragraphs = Set<String>()
            for node in doc.root.descendants() {
                let attrs = node.attributes
                if let id = attrs["id"] ?? attrs["xml:id"] {
                    if !anchors[doc.path, default: []].insert(id).inserted { report(.duplicateID, id, doc.id) }
                    let roles = ((attrs["epub:type"] ?? "") + " " + (attrs["role"] ?? "")).split(separator: " ")
                    if roles.contains(where: { ["footnote", "endnote", "doc-footnote", "doc-endnote"].contains($0) }) {
                        notes.append((doc.path, id, doc.id))
                    }
                }
                switch node.localName {
                case "h1", "h2", "h3", "h4", "h5", "h6":
                    let next = Int(node.localName.dropFirst()) ?? 0
                    if next > level + 1 { report(.headingLevel, node.localName, doc.id, .warning) }
                    level = next
                case "img":
                    if attrs["alt"] == nil && attrs["role"] != "presentation" {
                        report(.missingAlt, attrs["src"] ?? "", doc.id, .warning)
                    }
                    if blank(attrs["src"]) && blank(attrs["srcset"]) { report(.missingImage, "Missing src", doc.id) }
                case "p":
                    let paragraph = node.text.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !paragraph.isEmpty && !paragraphs.insert(paragraph).inserted {
                        report(.duplicateParagraph, String(paragraph.prefix(80)), doc.id, .warning)
                    }
                default: break
                }
            }
        }
        func check(_ href: String, base: String, id: String?, image: Bool = false) {
            switch PublicationURL.linkDestination(href, relativeTo: base) {
            case .external: return
            case .invalid: report(.brokenLink, href, id)
            case let .local(path, fragment):
                if !paths.contains(path) {
                    report(image ? .missingImage : .brokenLink, href, id)
                } else if let fragment, !fragment.isEmpty, let targets = anchors[path] {
                    if !targets.contains(fragment) { report(.brokenLink, href, id) }
                    referenced[path, default: []].insert(fragment)
                }
            }
        }
        for doc in documents {
            for link in doc.root.assetLinks(in: doc.path) {
                check(link.href, base: link.base, id: doc.id, image: link.illustration && link.attribute == "src")
            }
        }
        for resource in resources where resource.mediaType.isStylesheet {
            guard case let .file(path, data) = resource.source, let css = String(data: data, encoding: .utf8) else {
                continue
            }
            for link in AssetLink.css(css, base: path) {
                check(link.href, base: path, id: resource.id)
            }
        }
        var pending = navigation
        while let entry = pending.popLast() {
            if let href = entry.target { check(href, base: "_", id: nil) }
            pending += entry.children
        }
        for (path, id, chapter) in notes where referenced[path]?.contains(id) != true {
            report(.orphanNote, id, chapter, .warning)
        }
        return .init(issues: issues)
    }

    public struct RepairOptions: OptionSet, Sendable {
        public let rawValue: Int
        public init(rawValue: Int) { self.rawValue = rawValue }
        public static let metadata = Self(rawValue: 1)
        public static let chapterTitles = Self(rawValue: 2)
        public static let navigation = Self(rawValue: 4)
        public static let safe: Self = [.metadata, .chapterTitles, .navigation]
    }

    /// Fill missing labels and language without removing content or guessing link destinations.
    public func repair(options: RepairOptions = .safe) -> Self {
        var copy = self
        if options.contains(.chapterTitles) {
            for i in copy.documents.indices where copy.documents[i].title.allSatisfy(\.isWhitespace) {
                let heading = documents[i].root.descendants().first {
                    $0.localName == "h1" && !$0.text.allSatisfy(\.isWhitespace)
                }
                let title = heading?.text ?? "Chapter \(i + 1)"
                copy.documents[i].title = title
                copy.documents[i].root[child: .head]?[child: .title]?.children = [.text(title)]
            }
        }
        if options.contains(.metadata) {
            if metadata.title?.allSatisfy(\.isWhitespace) ?? true { copy.metadata.title = copy.chapters.first?.title }
            if metadata.language?.allSatisfy(\.isWhitespace) ?? true { copy.metadata.language = "und" }
        }
        if options.contains(.navigation), navigation.isEmpty { copy.navigation = copy.defaultNavigation() }
        return copy
    }
}
