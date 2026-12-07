#if canImport(FoundationEssentials)
    public import FoundationEssentials
#else
    public import Foundation
#endif

/// An identifier for a publication, including values imported from legacy files.
public enum PublicationIdentifier: RawRepresentable, Hashable, Sendable, ExpressibleByStringLiteral {
    /// A UUID serialized as a lowercase UUID URN.
    case uuid(UUID)
    /// An ISBN serialized in the ISBN URN namespace.
    case isbn(String)
    /// An ISSN serialized in the ISSN URN namespace.
    case issn(String)
    /// A DOI serialized as an HTTPS URL at doi.org.
    case doi(String)
    /// A URN assembled from its namespace identifier and namespace-specific value.
    case urn(namespace: String, value: String)
    /// A custom value stored verbatim.
    case custom(String)

    /// Preserves the original spelling of an imported identifier.
    ///
    /// - Parameters:
    ///   - rawValue: Serialized value to represent.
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

    /// Creates a `PublicationIdentifier` value.
    ///
    /// - Parameters:
    ///   - value: Value to encode or store.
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

    /// - Parameters:
    ///   - lhs: First identifier to compare.
    ///   - rhs: Second identifier to compare.
    public static func == (lhs: Self, rhs: Self) -> Bool { lhs.rawValue == rhs.rawValue }

    /// - Parameters:
    ///   - hasher: Hasher to receive the identifier’s serialized value.
    public func hash(into hasher: inout Hasher) { hasher.combine(rawValue) }
}
