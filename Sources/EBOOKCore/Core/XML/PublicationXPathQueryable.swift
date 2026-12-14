/// Queries a publication document or element.
public protocol PublicationXPathQueryable {
    func evaluateXPath(
        _ query: borrowing PublicationXPath,
        variables: PublicationXPath.Variables
    ) throws -> PublicationXPath.Result
}

extension PublicationXPathQueryable {
    public func xpath(
        _ expression: String,
        relativeTo selector: String? = nil,
        namespaces: [String: String] = [:],
        variables: PublicationXPath.Variables = [:]
    ) throws -> [PublicationXPath.Match] {
        try xpath(PublicationXPath(expression, relativeTo: selector, namespaces: namespaces), variables: variables)
    }

    public func xpath(
        _ query: borrowing PublicationXPath,
        variables: PublicationXPath.Variables = [:]
    ) throws -> [PublicationXPath.Match] {
        guard case let .nodes(value) = try evaluateXPath(query, variables: variables) else {
            throw PublicationXPath.Failure.expectedNodeSet
        }
        return value
    }

    public func xpathString(
        _ expression: String,
        relativeTo selector: String? = nil,
        namespaces: [String: String] = [:],
        variables: PublicationXPath.Variables = [:]
    ) throws -> String {
        try xpathString(
            PublicationXPath(expression, relativeTo: selector, namespaces: namespaces),
            variables: variables
        )
    }

    public func xpathString(
        _ query: borrowing PublicationXPath,
        variables: PublicationXPath.Variables = [:]
    ) throws -> String {
        guard case let .string(value) = try evaluateXPath(query, variables: variables) else {
            throw PublicationXPath.Failure.expectedString
        }
        return value
    }

    public func xpathNumber(
        _ expression: String,
        relativeTo selector: String? = nil,
        namespaces: [String: String] = [:],
        variables: PublicationXPath.Variables = [:]
    ) throws -> Double {
        try xpathNumber(
            PublicationXPath(expression, relativeTo: selector, namespaces: namespaces),
            variables: variables
        )
    }

    public func xpathNumber(
        _ query: borrowing PublicationXPath,
        variables: PublicationXPath.Variables = [:]
    ) throws -> Double {
        guard case let .number(value) = try evaluateXPath(query, variables: variables) else {
            throw PublicationXPath.Failure.expectedNumber
        }
        return value
    }

    public func xpathBool(
        _ expression: String,
        relativeTo selector: String? = nil,
        namespaces: [String: String] = [:],
        variables: PublicationXPath.Variables = [:]
    ) throws -> Bool {
        try xpathBool(PublicationXPath(expression, relativeTo: selector, namespaces: namespaces), variables: variables)
    }

    public func xpathBool(
        _ query: borrowing PublicationXPath,
        variables: PublicationXPath.Variables = [:]
    ) throws -> Bool {
        guard case let .boolean(value) = try evaluateXPath(query, variables: variables) else {
            throw PublicationXPath.Failure.expectedBool
        }
        return value
    }
}

/// Queries XML or HTML by resource or chapter ID.
public protocol PublicationXPathResources {
    func evaluateXPath(
        _ query: borrowing PublicationXPath,
        in id: String,
        variables: PublicationXPath.Variables
    ) throws -> PublicationXPath.Result
}

extension PublicationXPathResources {
    public func xpath(
        _ expression: String,
        in id: String,
        relativeTo selector: String? = nil,
        namespaces: [String: String] = [:],
        variables: PublicationXPath.Variables = [:]
    ) throws -> [PublicationXPath.Match] {
        try xpath(
            PublicationXPath(expression, relativeTo: selector, namespaces: namespaces),
            in: id,
            variables: variables
        )
    }

    public func xpath(
        _ query: borrowing PublicationXPath,
        in id: String,
        variables: PublicationXPath.Variables = [:]
    ) throws -> [PublicationXPath.Match] {
        guard case let .nodes(value) = try evaluateXPath(query, in: id, variables: variables) else {
            throw PublicationXPath.Failure.expectedNodeSet
        }
        return value
    }

    public func xpathString(
        _ expression: String,
        in id: String,
        relativeTo selector: String? = nil,
        namespaces: [String: String] = [:],
        variables: PublicationXPath.Variables = [:]
    ) throws -> String {
        try xpathString(
            PublicationXPath(expression, relativeTo: selector, namespaces: namespaces),
            in: id,
            variables: variables
        )
    }

    public func xpathString(
        _ query: borrowing PublicationXPath,
        in id: String,
        variables: PublicationXPath.Variables = [:]
    ) throws -> String {
        guard case let .string(value) = try evaluateXPath(query, in: id, variables: variables) else {
            throw PublicationXPath.Failure.expectedString
        }
        return value
    }

    public func xpathNumber(
        _ expression: String,
        in id: String,
        relativeTo selector: String? = nil,
        namespaces: [String: String] = [:],
        variables: PublicationXPath.Variables = [:]
    ) throws -> Double {
        try xpathNumber(
            PublicationXPath(expression, relativeTo: selector, namespaces: namespaces),
            in: id,
            variables: variables
        )
    }

    public func xpathNumber(
        _ query: borrowing PublicationXPath,
        in id: String,
        variables: PublicationXPath.Variables = [:]
    ) throws -> Double {
        guard case let .number(value) = try evaluateXPath(query, in: id, variables: variables) else {
            throw PublicationXPath.Failure.expectedNumber
        }
        return value
    }

    public func xpathBool(
        _ expression: String,
        in id: String,
        relativeTo selector: String? = nil,
        namespaces: [String: String] = [:],
        variables: PublicationXPath.Variables = [:]
    ) throws -> Bool {
        try xpathBool(
            PublicationXPath(expression, relativeTo: selector, namespaces: namespaces),
            in: id,
            variables: variables
        )
    }

    public func xpathBool(
        _ query: borrowing PublicationXPath,
        in id: String,
        variables: PublicationXPath.Variables = [:]
    ) throws -> Bool {
        guard case let .boolean(value) = try evaluateXPath(query, in: id, variables: variables) else {
            throw PublicationXPath.Failure.expectedBool
        }
        return value
    }
}
