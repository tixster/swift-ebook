import EBOOKCore

#if canImport(FoundationEssentials)
    public import FoundationEssentials
#else
    public import Foundation
#endif

extension EBOOK {
    public struct ResourceUsage: Equatable, Sendable {
        public enum Source: Equatable, Sendable {
            case document(String)
            case stylesheet(String)
            case navigation
            case cover
        }
        public let source: Source
        public let attribute: String
        public let reference: String
    }

    /// Direct static references. A stylesheet's URLs are attributed to the stylesheet itself.
    public func usages(of resourceID: String) throws -> [ResourceUsage] {
        guard resources.contains(where: { $0.id == resourceID }) else { throw Failure.unknownResource(resourceID) }
        return usageIndex()[resourceID] ?? []
    }

    /// Local assets without known direct references. Dynamic script references cannot be inferred.
    public func unusedResources() -> [Resource] {
        let index = usageIndex()
        return resources.filter {
            guard case .file = $0.source else { return false }
            return index[$0.id] == nil
        }
    }

    func usageIndex() -> [String: [ResourceUsage]] {
        var index: [String: [ResourceUsage]] = [:]
        var files: [[UInt8]: String] = [:]
        for item in resources {
            if case let .file(path, _) = item.source { files[Array(path.utf8)] = item.id }
        }
        func add(_ link: AssetLink, source: ResourceUsage.Source) {
            guard let path = link.path, let id = files[Array(path.utf8)] else { return }
            index[id, default: []].append(.init(source: source, attribute: link.attribute, reference: link.href))
        }
        if let id = coverResourceID {
            index[id, default: []].append(.init(source: .cover, attribute: "cover", reference: id))
        }
        func visit(_ item: NavigationItem) {
            if let href = item.target {
                add(.init(href: href, base: "_", attribute: MarkupAttribute.href.rawValue, illustration: false), source: .navigation)
            }
            item.children.forEach(visit)
        }
        navigation.forEach(visit)
        for document in documents {
            for link in document.root.assetLinks(in: document.path) { add(link, source: .document(document.id)) }
        }
        for item in resources where item.mediaType.isStylesheet {
            guard case let .file(path, bytes) = item.source, let css = String(data: bytes, encoding: .utf8) else {
                continue
            }
            for link in AssetLink.css(css, base: path) { add(link, source: .stylesheet(item.id)) }
        }
        return index
    }

    /// Groups byte-identical local resources in their original order. Hash collisions are checked by Data equality.
    public func duplicateResources() -> [[Resource]] {
        var indices: [Data: Int] = [:]
        var groups: [[Resource]] = []
        for item in resources {
            guard case let .file(_, bytes) = item.source else { continue }
            if let i = indices[bytes] {
                groups[i].append(item)
            } else {
                indices[bytes] = groups.count
                groups.append([item])
            }
        }
        return groups.filter { $0.count > 1 }
    }

    /// Replaces a local payload without changing its ID, path or declared media type.
    public func replacingResource(id: String, with bytes: Data) throws -> Self {
        guard let i = resources.firstIndex(where: { $0.id == id }) else { throw Failure.unknownResource(id) }
        guard case let .file(path, _) = resources[i].source else { throw Failure.invalidResource(id) }
        var copy = self
        copy.resources[i].source = .file(path: path, data: bytes)
        return copy
    }

    /// Refuses to remove a referenced asset unless all known references can be redirected.
    public func removingResource(id: String, redirectingTo replacementID: String? = nil) throws -> Self {
        guard let i = resources.firstIndex(where: { $0.id == id }) else { throw Failure.unknownResource(id) }
        guard case let .file(path, _) = resources[i].source else { throw Failure.invalidResource(id) }
        var copy = self
        if let replacementID {
            guard let target = resources.first(where: { $0.id == replacementID }) else {
                throw Failure.unknownResource(replacementID)
            }
            guard id != replacementID, target.mediaType == resources[i].mediaType,
                case let .file(destination, _) = target.source
            else { throw Failure.invalidResource(replacementID) }
            func redirect(_ value: String, from base: String) -> String? {
                guard case let .local(resolved, _) = PublicationURL.linkDestination(value, relativeTo: base),
                    resolved.utf8.elementsEqual(path.utf8)
                else { return nil }
                return PublicationURL.href(for: destination, relativeTo: base)
                    + value.drop(while: { $0 != "?" && $0 != "#" })
            }
            if coverResourceID == id { copy.coverResourceID = replacementID }
            func update(_ item: NavigationItem) -> NavigationItem {
                var item = item
                if let href = item.target { item.target = redirect(href, from: "_") ?? href }
                item.children = item.children.map(update)
                return item
            }
            copy.navigation = navigation.map(update)
            for index in documents.indices {
                let doc = documents[index]
                guard doc.root[child: .head]?[child: .base] == nil else { continue }
                copy.documents[index].root.rewriteLinks { redirect($0, from: doc.path) }
            }
            for index in resources.indices where resources[index].mediaType.isStylesheet {
                guard case let .file(base, data) = resources[index].source,
                    let css = String(data: data, encoding: .utf8)
                else { continue }
                let revised = AssetLink.rewriteCSS(css) { redirect($0, from: base) }
                if revised != css { copy.resources[index].source = .file(path: base, data: Data(revised.utf8)) }
            }
        }
        guard try copy.usages(of: id).isEmpty else { throw Failure.resourceInUse(id) }
        copy.resources.remove(at: i)
        return copy
    }
}
