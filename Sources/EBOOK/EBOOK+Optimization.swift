import EBOOKCore
import Foundation

extension EBOOK {
    public struct OptimizationOptions: OptionSet, Sendable {
        public let rawValue: Int
        public init(rawValue: Int) { self.rawValue = rawValue }
        public static let deduplicateResources = Self(rawValue: 1)
        public static let removeUnusedResources = Self(rawValue: 2)
        public static let removeEmptyChapters = Self(rawValue: 4)
        public static let normalizePaths = Self(rawValue: 8)
        public static let cleanMarkup = Self(rawValue: 16)
        public static let extractRepeatedStyles = Self(rawValue: 32)
    }

    public struct OptimizationReport: Sendable, Equatable {
        /// Uncompressed XML and local payload sizes, excluding generated packaging and metadata.
        public fileprivate(set) var originalBytes = 0
        public fileprivate(set) var optimizedBytes = 0
        public var savedBytes: Int { originalBytes - optimizedBytes }
        public fileprivate(set) var removedResources: [String] = []
        public fileprivate(set) var removedChapters: [String] = []
        public fileprivate(set) var redirectedIDs: [String: String] = [:]
        public fileprivate(set) var renamedPaths: [String: String] = [:]
        public fileprivate(set) var cleanedNodes = 0
        public fileprivate(set) var extractedStyles = 0
        /// IDs of documents or resources whose references cannot be safely rewritten.
        public fileprivate(set) var blockers: [String] = []
    }

    public struct OptimizationResult: Sendable {
        public let book: EBOOK
        public let report: OptimizationReport
    }

    /// Runs only the requested passes on a copy. Inspect the report before writing the result.
    public func optimized(options: OptimizationOptions) throws -> OptimizationResult {
        var copy = try resolvingResources()
        var report = OptimizationReport()
        report.originalBytes = try copy.payloadBytes()
        if options.contains(.cleanMarkup) {
            for i in copy.documents.indices where copy.documents[i].mediaType == .xhtml {
                copy.documents[i].root.cleanMarkup(count: &report.cleanedNodes)
            }
        }
        if options.contains(.extractRepeatedStyles) {
            report.extractedStyles = try copy.extractStyles(minimumOccurrences: 2)
        }
        if !options.subtracting([.cleanMarkup, .extractRepeatedStyles]).isEmpty {
            try copy.validateOptimizationInputs()
            report.blockers = copy.referenceBlockers()
            if report.blockers.isEmpty {
                if options.contains(.removeEmptyChapters) { copy.removeEmptyChapters(&report) }
                if options.contains(.removeUnusedResources) { copy.pruneAssets(&report) }
                try copy.rewriteAssets(options, &report)
            }
        }
        report.optimizedBytes = try copy.payloadBytes()
        return .init(book: copy, report: report)
    }

    private func payloadBytes() throws -> Int {
        var size = 0
        for document in documents { size += try document.root.data().count }
        for item in resources {
            if case let .file(_, bytes) = item.source { size += bytes.count }
        }
        return size
    }

    func validateOptimizationInputs() throws {
        var ids = Set<String>()
        var paths = Set<String>()
        func check(_ id: String, _ path: String?) throws {
            guard ids.insert(id).inserted else { throw Failure.duplicateID(id) }
            if let path, !paths.insert(path.lowercased()).inserted { throw Failure.duplicatePath(path) }
        }
        for document in documents { try check(document.id, document.path) }
        for resource in resources {
            switch resource.source {
            case let .file(path, _): try check(resource.id, path)
            case .remote: try check(resource.id, nil)
            }
        }
    }

    func referenceBlockers() -> [String] {
        var ids: [String] = []
        for doc in documents {
            if doc.properties.contains(.scripted)
                || doc.root.descendants().contains(where: { node in
                    node.tag == .script || node.tag == .base || node.attributes[.xmlBase] != nil
                        || node.attributes.keys.contains(where: { $0.hasPrefix("on") })
                })
            {
                ids.append(doc.id)
            }
        }
        for item in resources {
            guard case let .file(_, bytes) = item.source else { continue }
            let type = item.mediaType
            if type.isScript || type.isVector || type.rawValue.hasSuffix("+xml") || type == .xml
                || (type.isStylesheet && String(data: bytes, encoding: .utf8) == nil)
            {
                ids.append(item.id)
            }
        }
        return ids
    }

    private mutating func removeEmptyChapters(_ report: inout OptimizationReport) {
        var protected = Set<String>()
        func collect(_ links: [AssetLink]) { protected.formUnion(links.compactMap(\.path)) }
        for doc in documents { collect(doc.root.assetLinks(in: doc.path)) }
        for item in resources where item.mediaType.isStylesheet {
            if case let .file(path, bytes) = item.source {
                collect(AssetLink.css(String(decoding: bytes, as: UTF8.self), base: path))
            }
        }
        func protect(_ items: [NavigationItem]) {
            for item in items {
                if !item.children.isEmpty, let target = item.target,
                    case let .local(path, _) = PublicationURL.linkDestination(target, relativeTo: "_")
                {
                    protected.insert(path)
                }
                protect(item.children)
            }
        }
        protect(navigation)
        var remaining = chapters.count
        var removed: Set<String> = []
        documents.removeAll { doc in
            guard remaining > 1, doc.readingOrder == .linear, doc.mediaType == .xhtml, doc.properties.isEmpty,
                !protected.contains(doc.path), let body = doc.root[child: .body], body.isEmptyProse
            else { return false }
            remaining -= 1
            report.removedChapters.append(doc.id)
            removed.insert(doc.path)
            return true
        }
        func keep(_ item: NavigationItem) -> NavigationItem? {
            if let target = item.target,
                case let .local(path, _) = PublicationURL.linkDestination(target, relativeTo: "_"),
                removed.contains(path)
            {
                return nil
            }
            var item = item
            item.children = item.children.compactMap(keep)
            return item
        }
        navigation = navigation.compactMap(keep)
    }

    mutating func pruneAssets(_ report: inout OptimizationReport, keepDeclared: Bool = true) {
        var reachable = Set<String>()
        var edges: [String: [String]] = [:]
        for (id, uses) in usageIndex() {
            for usage in uses {
                if case let .stylesheet(sheet) = usage.source {
                    edges[sheet, default: []].append(id)
                } else {
                    reachable.insert(id)
                }
            }
        }
        if keepDeclared {
            for item in resources where !item.properties.isEmpty { reachable.insert(item.id) }
        }
        var pending = Array(reachable)
        while let id = pending.popLast() {
            for linked in edges[id] ?? [] where reachable.insert(linked).inserted { pending.append(linked) }
        }
        resources.removeAll { item in
            guard case .file = item.source, !reachable.contains(item.id) else { return false }
            report.removedResources.append(item.id)
            return true
        }
    }

    private mutating func rewriteAssets(_ options: OptimizationOptions, _ report: inout OptimizationReport) throws {
        guard options.contains(.normalizePaths) || options.contains(.deduplicateResources) else { return }
        var paths = documents.map(\.path)
        paths += resources.compactMap { if case let .file(path, _) = $0.source { path } else { nil } }
        var reserved = Set(paths.map { $0.lowercased() })
        var destinations: [String: String] = [:]
        if options.contains(.normalizePaths) {
            for path in paths {
                let normalized = path.precomposedStringWithCanonicalMapping.map {
                    $0.isWhitespace ? Character("-") : $0
                }
                let candidate = String(normalized)
                guard candidate != path, reserved.insert(candidate.lowercased()).inserted else { continue }
                destinations[path] = candidate
                report.renamedPaths[path] = candidate
            }
        }
        if options.contains(.deduplicateResources) {
            for group in duplicateResources() {
                var kept: [MediaType: Resource] = [:]
                for item in group where item.properties.isEmpty && !item.mediaType.isStylesheet {
                    guard let first = kept[item.mediaType] else {
                        kept[item.mediaType] = item
                        continue
                    }
                    guard case let .file(old, _) = item.source, case let .file(target, _) = first.source else {
                        continue
                    }
                    destinations[old] = destinations[target] ?? target
                    report.renamedPaths[old] = nil
                    report.redirectedIDs[item.id] = first.id
                    report.removedResources.append(item.id)
                }
            }
            resources.removeAll { report.redirectedIDs[$0.id] != nil }
            if let id = coverResourceID { coverResourceID = report.redirectedIDs[id] ?? id }
        }
        relocateFiles(destinations)
    }

    mutating func relocateFiles(_ destinations: [String: String]) {
        guard !destinations.isEmpty else { return }
        func redirect(_ value: String, from base: String) -> String? {
            guard !value.isEmpty, !value.hasPrefix("#"), !value.hasPrefix("?"),
                case let .local(path, _) = PublicationURL.linkDestination(value, relativeTo: base),
                destinations[path] != nil || destinations[base] != nil
            else { return nil }
            return PublicationURL.href(for: destinations[path] ?? path, relativeTo: destinations[base] ?? base)
                + value.drop(while: { $0 != "?" && $0 != "#" })
        }
        for i in documents.indices {
            let path = documents[i].path
            documents[i].root.rewriteLinks { redirect($0, from: path) }
            documents[i].path = destinations[path] ?? path
        }
        for i in resources.indices {
            guard case let .file(path, data) = resources[i].source else { continue }
            var bytes = data
            if resources[i].mediaType.isStylesheet {
                let css = String(decoding: data, as: UTF8.self)
                bytes = Data(AssetLink.rewriteCSS(css) { redirect($0, from: path) }.utf8)
            }
            resources[i].source = .file(path: destinations[path] ?? path, data: bytes)
        }
        func update(_ item: NavigationItem) -> NavigationItem {
            var item = item
            if let target = item.target { item.target = redirect(target, from: "_") ?? target }
            item.children = item.children.map(update)
            return item
        }
        navigation = navigation.map(update)
        for i in metadata.additional.indices where metadata.additional[i].kind == .link {
            if let value = redirect(metadata.additional[i].value, from: "_") {
                metadata.additional[i].value = value
            }
        }
    }
}

extension EBOOK.Element {
    fileprivate var isEmptyProse: Bool {
        guard [.body, .div, .p, .span, .br].contains(tag), attributes.isEmpty else { return false }
        return children.allSatisfy {
            switch $0 {
            case let .element(child): child.isEmptyProse
            case let .text(value): value.allSatisfy(\.isWhitespace)
            case .comment: true
            case .processingInstruction: false
            }
        }
    }

    fileprivate mutating func cleanMarkup(count: inout Int) {
        guard ![.pre, .code, .style, .script, .svg, .math].contains(tag), attributes[.xmlSpace] != "preserve" else {
            return
        }
        var result: [EBOOK.Node] = []
        for node in children {
            switch node {
            case .comment: count += 1
            case var .element(child):
                child.cleanMarkup(count: &count)
                if child.tag == .span && child.attributes.isEmpty {
                    result += child.children
                    count += 1
                } else {
                    result.append(.element(child))
                }
            default: result.append(node)
            }
        }
        children = result
    }
}
