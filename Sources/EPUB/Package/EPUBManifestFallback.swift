import EBOOKCore
import Foundation

enum EPUBManifestFallback {
    typealias Resource = EPUB.Resource
    typealias Diagnostic = EPUB.Diagnostic

    static func modules(_ value: String) -> [String] {
        value.components(separatedBy: ",").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
    }

    static func isModuleName(_ value: String) -> Bool {
        !value.isEmpty && !value.contains(",") && !value.contains(where: \.isWhitespace)
    }

    static func diagnostics(
        version: EPUB.Version,
        resources: [Resource],
        byID: [String: Resource]
    ) -> [Diagnostic] {
        var issues: [Diagnostic] = []
        var checked: Set<String> = []
        for resource in resources {
            if let target = resource.fallbackID, byID[target] == nil {
                issues.append(missing(resource.id, target))
            }
            if let css = resource.fallbackStyleID, byID[css]?.mediaType != MediaType.css || css == resource.id {
                issues.append(.init(code: .invalidFallback, context: "\(resource.id)/@fallback-style: \(css)"))
            }
            if resource.requiredNamespace != nil || resource.fallbackStyleID != nil || !resource.requiredModules.isEmpty
            {
                let namespace = resource.requiredNamespace.flatMap { URLComponents(string: $0)?.scheme }
                let preferred = [MediaType.xhtml, MediaType.dtbook, MediaType.legacyOEB].contains(resource.mediaType)
                if version != .epub2 || namespace == nil
                    || (resource.fallbackID == nil && resource.fallbackStyleID == nil)
                    || (preferred && resource.requiredModules.isEmpty)
                    || !resource.requiredModules.allSatisfy(isModuleName)
                {
                    issues.append(.init(code: .invalidFallback, context: "\(resource.id)/XML fallback"))
                }
            }
            var visited: Set<String> = []
            var current: Resource? = resource
            while let item = current, !checked.contains(item.id) {
                guard visited.insert(item.id).inserted else {
                    issues.append(.init(code: .fallbackCycle, context: item.id))
                    break
                }
                current = item.fallbackID.flatMap { byID[$0] }
            }
            checked.formUnion(visited)
        }
        return issues
    }

    static func chain(from resource: Resource, byID: [String: Resource]) throws -> [Resource] {
        var visited: Set<String> = [resource.id]
        var chain: [Resource] = []
        var current = resource
        while let id = current.fallbackID {
            guard let target = byID[id] else { throw EPUB.Failure.invalidBook([missing(current.id, id)]) }
            guard visited.insert(id).inserted else {
                throw EPUB.Failure.invalidBook([.init(code: .fallbackCycle, context: id)])
            }
            chain.append(target)
            current = target
        }
        return chain
    }

    private static func missing(_ item: String, _ target: String) -> Diagnostic {
        Diagnostic(code: .invalidFallback, context: "\(item)/@fallback: \(target)")
    }
}
