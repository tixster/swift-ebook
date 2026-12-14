public import EBOOKCore

#if canImport(FoundationEssentials)
    import FoundationEssentials
#else
    import Foundation
#endif

extension EBOOK {
    public enum MergeStrategy: Sendable { case preserveVolumes, flat }
    public enum SplitStrategy: Sendable { case chapterCount(Int) }

    /// Each volume gets a directory, so internal XHTML and CSS URLs stay relative to the same files.
    /// The first volume supplies publication metadata unless overridden.
    public static func merging(
        _ volumes: [Self],
        strategy: MergeStrategy = .preserveVolumes,
        metadata: PublicationMetadata? = nil
    ) throws -> Self {
        guard let first = volumes.first else { throw ChapterEditError.invalidSelection }
        var result = Self(metadata: metadata ?? first.metadata, pathLayout: first.pathLayout)
        result.pageProgressionDirection = first.pageProgressionDirection
        if metadata == nil { result.metadata[.identifier] = [] }
        for (index, volume) in volumes.enumerated() {
            let source = try volume.resolvingResources()
            try source.validateOptimizationInputs()
            guard !source.chapters.isEmpty else { throw ChapterEditError.invalidSelection }
            let prefix = "v\(index + 1)"
            let label = source.metadata.title ?? prefix
            var ids = Set<String>()
            func unique(_ id: String) -> String {
                Self.allocateID(prefix + "-" + (PublicationXML.isNCName(id) ? id : "asset"), used: &ids)
            }
            func moved(_ original: NavigationItem) -> NavigationItem {
                var item = original
                if let href = item.target, item.localPath != nil { item.target = prefix + "/" + href }
                item.children = item.children.map(moved)
                return item
            }
            if index == 0 && metadata == nil {
                result.metadata.additional = source.metadata.additional.map { entry in
                    var updated = entry
                    if entry.kind == .link, case .local = PublicationURL.linkDestination(entry.value, relativeTo: "_") {
                        updated.value = prefix + "/" + entry.value
                    }
                    return updated
                }
            }
            let contents = (source.navigation.isEmpty ? source.defaultNavigation() : source.navigation).map(moved)
            var coverPath: String?
            for var asset in source.resources {
                let isCover = asset.id == source.coverResourceID
                asset.id = unique(asset.id)
                if case let .file(path, bytes) = asset.source {
                    asset.source = .file(path: prefix + "/" + path, data: bytes)
                    if isCover { coverPath = prefix + "/" + path }
                }
                if isCover && index == 0 { result.coverResourceID = asset.id }
                result.resources.append(asset)
            }
            var target: String?
            if strategy == .preserveVolumes, let coverPath {
                let firstPage = source.chapters[0]
                let hasCover = firstPage.root.assetLinks(in: firstPage.path).contains {
                    $0.illustration && $0.path.map { prefix + "/" + $0 } == coverPath
                }
                if hasCover {
                    target = PublicationURL.href(for: prefix + "/" + firstPage.path)
                } else {
                    let page = try Document(
                        id: unique("cover"),
                        title: label,
                        path: prefix + "-cover.xhtml",
                        language: source.metadata.language,
                        includeTitleHeading: false,
                        blocks: [
                            .image(source: PublicationURL.href(for: coverPath), alternativeText: label).maxWidth(
                                .percent(100)
                            )
                        ]
                    )
                    result.documents.append(page)
                    target = PublicationURL.href(for: page.path)
                }
            }
            for var doc in source.documents {
                doc.id = unique(doc.id)
                doc.path = prefix + "/" + doc.path
                result.documents.append(doc)
            }
            if strategy == .preserveVolumes {
                result.navigation.append(.init(title: label, target: target, children: contents))
            } else {
                result.navigation += contents
            }
        }
        return result
    }

    /// Keep the first linear documents and their linked supplementary material.
    public func sample(chapterCount: Int) throws -> Self {
        guard chapterCount > 0 else { throw ChapterEditError.invalidSelection }
        let source = try resolvingResources()
        return try source.selection(Array(source.chapters.prefix(chapterCount)))
    }

    public func splitting(by strategy: SplitStrategy) throws -> [Self] {
        let source = try resolvingResources()
        let chapters = source.chapters
        switch strategy {
        case let .chapterCount(count):
            guard count > 0, !chapters.isEmpty else { throw ChapterEditError.invalidSelection }
            return try stride(from: 0, to: chapters.count, by: min(count, chapters.count)).map { start in
                try source.selection(Array(chapters[start...].prefix(count)))
            }
        }
    }

    /// Extract a nonempty, zero-based range in primary reading order.
    public func extract(chapters range: Range<Int>) throws -> Self {
        let source = try resolvingResources()
        let linear = source.chapters
        guard range.lowerBound >= 0, range.upperBound <= linear.count else { throw ChapterEditError.invalidSelection }
        return try source.selection(Array(linear[range]))
    }

    private func selection(_ selected: [Document]) throws -> Self {
        guard !selected.isEmpty else { throw ChapterEditError.invalidSelection }
        try validateOptimizationInputs()
        var keep = Set(selected.map(\.path))
        let auxiliary = Dictionary(
            uniqueKeysWithValues: documents.filter { $0.readingOrder != .linear }.map { ($0.path, $0) }
        )
        var queue = selected
        while let doc = queue.popLast() {
            for link in doc.root.assetLinks(in: doc.path) {
                if let path = link.path, let extra = auxiliary[path], keep.insert(path).inserted {
                    queue.append(extra)
                }
            }
        }
        var output = self
        output.metadata[.identifier] = ["urn:uuid:" + UUID().uuidString.lowercased()]
        output.documents.removeAll { !keep.contains($0.path) }
        let removed = Set(documents.map(\.path)).subtracting(keep)
        func trimmed(_ original: NavigationItem) -> [NavigationItem] {
            var item = original
            item.children = item.children.flatMap(trimmed)
            if let path = item.localPath, removed.contains(path) { return item.children }
            if item.target == nil && item.children.isEmpty { return [] }
            return [item]
        }
        output.navigation = navigation.flatMap(trimmed)
        for i in output.documents.indices {
            let path = output.documents[i].path
            output.documents[i].root.unlink(removed, from: path)
            if output.documents[i].root.assetLinks(in: path).contains(where: { $0.path.map(removed.contains) == true })
            {
                throw ChapterEditError.chapterInUse(path)
            }
        }
        var report = OptimizationReport()
        output.pruneAssets(&report, keepDeclared: false)
        let includedPaths = keep.union(
            output.resources.compactMap { asset -> String? in
                guard case let .file(path, _) = asset.source else { return nil }
                return path
            }
        )
        output.metadata.additional.removeAll { entry in
            guard entry.kind == .link,
                case let .local(path, _) = PublicationURL.linkDestination(entry.value, relativeTo: "_")
            else {
                return false
            }
            return !includedPaths.contains(path)
        }
        output.globalStylesheetIDs.removeAll { report.removedResources.contains($0) }
        for sheet in output.resources where sheet.mediaType.isStylesheet {
            if case let .file(path, bytes) = sheet.source,
                AssetLink.css(String(decoding: bytes, as: UTF8.self), base: path).contains(where: {
                    $0.path.map(removed.contains) == true
                })
            {
                throw ChapterEditError.chapterInUse(path)
            }
        }
        return output
    }
}

private extension EBOOK.Element {
    /// Preserve the text and local anchor when its destination is in a different volume.
    mutating func unlink(_ omitted: Set<String>, from path: String) {
        if tag == .a, let href = attributes[.href],
            case let .local(destination, _) = PublicationURL.linkDestination(href, relativeTo: path),
            omitted.contains(destination)
        {
            name = "span"
            attributes[.href] = nil
            attributes[.epubType] = nil
            attributes["role"] = nil
        }
        for i in children.indices {
            guard case var .element(element) = children[i] else { continue }
            element.unlink(omitted, from: path)
            children[i] = .element(element)
        }
    }
}
