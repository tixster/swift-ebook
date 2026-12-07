import EBOOKCore

extension PublicationXML.Element {
    private static let fb2Namespace = XMLNamespace.fictionBook

    var link: String? { attribute("href", in: XMLNamespace.xlink) }

    func isFB2(_ name: String) -> Bool { matches(name, in: Self.fb2Namespace) }
    func first(_ name: String) -> PublicationXML.Element? { first(name, in: Self.fb2Namespace) }
    func all(_ name: String) -> [PublicationXML.Element] { all(name, in: Self.fb2Namespace) }
}
