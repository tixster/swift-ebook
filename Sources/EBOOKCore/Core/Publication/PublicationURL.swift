import struct Foundation.URLComponents

package func fragmentHref(_ identifier: String) -> String {
    var components = URLComponents()
    components.fragment = identifier
    return "#" + (components.percentEncodedFragment ?? identifier)
}

package enum PublicationURL {
    package static func href(for path: String) -> String {
        var components = URLComponents()
        components.path = path
        return components.percentEncodedPath
    }

    package static func href(for path: String, relativeTo source: String) -> String {
        let sourceDirectory = source.split(separator: "/").dropLast()
        let destination = path.split(separator: "/")
        let shared = zip(sourceDirectory, destination.dropLast()).prefix { $0.utf8.elementsEqual($1.utf8) }.count
        let relativePath =
            String(repeating: "../", count: sourceDirectory.count - shared)
            + destination.dropFirst(shared).joined(separator: "/")
        return href(for: relativePath)
    }

    package static func resolve(_ encodedPath: String, relativeTo base: String, allowDirectory: Bool = false) -> String?
    {
        guard !encodedPath.hasPrefix("/") else { return nil }
        if encodedPath.isEmpty { return base }

        let baseParts = base.split(separator: "/")
        var components = (base.hasSuffix("/") ? baseParts[...] : baseParts.dropLast()).map(String.init)
        var parts = encodedPath.split(separator: "/", omittingEmptySubsequences: false)
        let trailingSlash = parts.last?.isEmpty == true
        if trailingSlash { parts.removeLast() }
        var directory = trailingSlash
        for (index, part) in parts.enumerated() {
            guard let name = part.removingPercentEncoding, !name.isEmpty,
                !name.contains("/"), !name.contains("\\"), !name.contains("\0")
            else { return nil }
            if index == parts.count - 1 && (name == "." || name == "..") { directory = true }
            switch name {
            case ".": continue
            case "..":
                guard !components.isEmpty else { return nil }
                components.removeLast()
            default: components.append(name)
            }
        }
        if directory {
            guard allowDirectory else { return nil }
            return components.isEmpty ? "" : components.joined(separator: "/") + "/"
        }
        return components.isEmpty ? nil : components.joined(separator: "/")
    }

    package enum LinkDestination {
        case local(path: String, fragment: String?)
        case external
        case invalid
    }

    package static func linkDestination(
        _ href: String,
        relativeTo base: String,
        allowDirectory: Bool = false
    ) -> LinkDestination {
        guard let components = URLComponents(string: href) else { return .invalid }
        if components.scheme != nil || components.host != nil { return .external }
        guard let path = resolve(components.percentEncodedPath, relativeTo: base, allowDirectory: allowDirectory),
            allowDirectory || (!path.isEmpty && !path.hasSuffix("/"))
        else { return .invalid }
        guard let encodedFragment = components.percentEncodedFragment else { return .local(path: path, fragment: nil) }
        guard let fragment = encodedFragment.removingPercentEncoding else { return .invalid }
        return .local(path: path, fragment: fragment)
    }
}
