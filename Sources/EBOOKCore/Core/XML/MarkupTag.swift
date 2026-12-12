/// A namespace-local XML element name. Unknown names round-trip through rawValue.
public struct MarkupTag: RawRepresentable, Hashable, Sendable {
    public let rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }

    public static let html = Self(rawValue: "html")
    public static let head = Self(rawValue: "head")
    public static let body = Self(rawValue: "body")
    public static let title = Self(rawValue: "title")
    public static let base = Self(rawValue: "base")
    public static let meta = Self(rawValue: "meta")
    public static let link = Self(rawValue: "link")
    public static let style = Self(rawValue: "style")
    public static let script = Self(rawValue: "script")
    public static let template = Self(rawValue: "template")
    public static let nav = Self(rawValue: "nav")
    public static let main = Self(rawValue: "main")
    public static let header = Self(rawValue: "header")
    public static let footer = Self(rawValue: "footer")
    public static let section = Self(rawValue: "section")
    public static let article = Self(rawValue: "article")
    public static let aside = Self(rawValue: "aside")
    public static let div = Self(rawValue: "div")

    public static let p = Self(rawValue: "p")
    public static let h1 = Self(rawValue: "h1")
    public static let h2 = Self(rawValue: "h2")
    public static let h3 = Self(rawValue: "h3")
    public static let h4 = Self(rawValue: "h4")
    public static let h5 = Self(rawValue: "h5")
    public static let h6 = Self(rawValue: "h6")
    public static let blockquote = Self(rawValue: "blockquote")
    public static let pre = Self(rawValue: "pre")
    public static let hr = Self(rawValue: "hr")
    public static let br = Self(rawValue: "br")
    public static let address = Self(rawValue: "address")
    public static let figure = Self(rawValue: "figure")
    public static let figcaption = Self(rawValue: "figcaption")
    public static let details = Self(rawValue: "details")
    public static let summary = Self(rawValue: "summary")

    public static let ol = Self(rawValue: "ol")
    public static let ul = Self(rawValue: "ul")
    public static let li = Self(rawValue: "li")
    public static let menu = Self(rawValue: "menu")
    public static let dl = Self(rawValue: "dl")
    public static let dt = Self(rawValue: "dt")
    public static let dd = Self(rawValue: "dd")
    public static let table = Self(rawValue: "table")
    public static let caption = Self(rawValue: "caption")
    public static let colgroup = Self(rawValue: "colgroup")
    public static let col = Self(rawValue: "col")
    public static let thead = Self(rawValue: "thead")
    public static let tbody = Self(rawValue: "tbody")
    public static let tfoot = Self(rawValue: "tfoot")
    public static let tr = Self(rawValue: "tr")
    public static let th = Self(rawValue: "th")
    public static let td = Self(rawValue: "td")

    public static let a = Self(rawValue: "a")
    public static let img = Self(rawValue: "img")
    public static let picture = Self(rawValue: "picture")
    public static let source = Self(rawValue: "source")
    public static let audio = Self(rawValue: "audio")
    public static let video = Self(rawValue: "video")
    public static let object = Self(rawValue: "object")
    public static let track = Self(rawValue: "track")
    public static let kbd = Self(rawValue: "kbd")
    public static let samp = Self(rawValue: "samp")
    public static let tt = Self(rawValue: "tt")
    public static let `var` = Self(rawValue: "var")
    public static let dfn = Self(rawValue: "dfn")
    public static let q = Self(rawValue: "q")
    public static let ins = Self(rawValue: "ins")
    public static let iframe = Self(rawValue: "iframe")
    public static let svg = Self(rawValue: "svg")
    public static let math = Self(rawValue: "math")
    public static let form = Self(rawValue: "form")
    public static let image = Self(rawValue: "image")
    public static let desc = Self(rawValue: "desc")

    public static let span = Self(rawValue: "span")
    public static let strong = Self(rawValue: "strong")
    public static let b = Self(rawValue: "b")
    public static let em = Self(rawValue: "em")
    public static let i = Self(rawValue: "i")
    public static let u = Self(rawValue: "u")
    public static let s = Self(rawValue: "s")
    public static let strike = Self(rawValue: "strike")
    public static let del = Self(rawValue: "del")
    public static let sub = Self(rawValue: "sub")
    public static let sup = Self(rawValue: "sup")
    public static let code = Self(rawValue: "code")
    public static let mark = Self(rawValue: "mark")
    public static let time = Self(rawValue: "time")
    public static let ruby = Self(rawValue: "ruby")
    public static let rt = Self(rawValue: "rt")
    public static let rp = Self(rawValue: "rp")

    public static let poem = Self(rawValue: "poem")
    public static let stanza = Self(rawValue: "stanza")
    public static let v = Self(rawValue: "v")
    public static let subtitle = Self(rawValue: "subtitle")
    public static let textAuthor = Self(rawValue: "text-author")
    public static let cite = Self(rawValue: "cite")
    public static let emptyLine = Self(rawValue: "empty-line")
    public static let epigraph = Self(rawValue: "epigraph")
    public static let annotation = Self(rawValue: "annotation")
    public static let history = Self(rawValue: "history")
    public static let emphasis = Self(rawValue: "emphasis")
    public static let strikethrough = Self(rawValue: "strikethrough")
    public static let date = Self(rawValue: "date")
    public static let stylesheet = Self(rawValue: "stylesheet")
    public static let binary = Self(rawValue: "binary")

    public static let level = Self(rawValue: "level")
    public static let level1 = Self(rawValue: "level1")
    public static let level2 = Self(rawValue: "level2")
    public static let level3 = Self(rawValue: "level3")
    public static let level4 = Self(rawValue: "level4")
    public static let level5 = Self(rawValue: "level5")
    public static let level6 = Self(rawValue: "level6")

    public var headingLevel: Int? {
        switch self {
        case .h1: 1
        case .h2: 2
        case .h3: 3
        case .h4: 4
        case .h5: 5
        case .h6: 6
        default: nil
        }
    }

    package var breaksText: Bool {
        switch self {
        case .p, .v, .subtitle, .textAuthor, .div, .section, .article, .aside, .header, .footer, .li,
            .blockquote, .pre, .tr, .figcaption, .dt, .dd, .title, .desc:
            true
        default: headingLevel != nil
        }
    }

    package var excludesText: Bool {
        switch self {
        case .head, .script, .style, .template: true
        default: false
        }
    }
}

extension PublicationXML.Element {
    package var tag: MarkupTag { .init(rawValue: localName) }
    package func first(_ tag: MarkupTag, in namespace: String) -> PublicationXML.Element? {
        first(tag.rawValue, in: namespace)
    }
    package func all(_ tag: MarkupTag, in namespace: String) -> [PublicationXML.Element] {
        all(tag.rawValue, in: namespace)
    }
    package func matches(_ tag: MarkupTag, in namespace: String) -> Bool { matches(tag.rawValue, in: namespace) }
}

extension RichTextXML {
    package static func element(_ tag: MarkupTag, attributes: [String: String], content: String?) throws -> String {
        try element(tag.rawValue, attributes: attributes, content: content)
    }
}
