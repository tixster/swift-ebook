#if canImport(FoundationEssentials)
    public import FoundationEssentials
#else
    public import Foundation
#endif

/// An identifier for a publication, including values imported from legacy files.
public enum PublicationIdentifier: RawRepresentable, Hashable, Sendable, ExpressibleByStringLiteral {
    case uuid(UUID)
    case isbn(String)
    case issn(String)
    case doi(String)
    case urn(namespace: String, value: String)
    case custom(String)

    /// Preserves the original spelling of an imported identifier.
    public init(rawValue: String) {
        if rawValue.hasPrefix("urn:") {
            let components = rawValue.split(separator: ":", maxSplits: 2, omittingEmptySubsequences: false)
            if components.count == 3, !components[1].isEmpty {
                let value = String(components[2])
                switch components[1] {
                case "uuid":
                    if let uuid = UUID(uuidString: value), uuid.uuidString.lowercased() == value {
                        self = .uuid(uuid)
                    } else {
                        self = .urn(namespace: "uuid", value: value)
                    }
                case "isbn": self = .isbn(value)
                case "issn": self = .issn(value)
                default: self = .urn(namespace: String(components[1]), value: value)
                }
                return
            }
        }
        let doiPrefix = "https://doi.org/"
        self = rawValue.hasPrefix(doiPrefix) ? .doi(String(rawValue.dropFirst(doiPrefix.count))) : .custom(rawValue)
    }

    public init(stringLiteral value: String) { self.init(rawValue: value) }

    public var rawValue: String {
        switch self {
        case .uuid(let uuid): "urn:uuid:" + uuid.uuidString.lowercased()
        case .isbn(let value): "urn:isbn:" + value
        case .issn(let value): "urn:issn:" + value
        case .doi(let value): "https://doi.org/" + value
        case .urn(let namespace, let value): "urn:" + namespace + ":" + value
        case .custom(let value): value
        }
    }

    public static func == (lhs: Self, rhs: Self) -> Bool { lhs.rawValue == rhs.rawValue }

    public func hash(into hasher: inout Hasher) { hasher.combine(rawValue) }
}
