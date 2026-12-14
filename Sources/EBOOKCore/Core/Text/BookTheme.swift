/// Reusable CSS for the shared book model. Later rules override earlier ones.
public struct BookTheme: Equatable, Sendable {
    public private(set) var stylesheet = BookStylesheet()
    public init() {}

    public func rule(_ selector: BookStylesheet.Selector, _ style: BookStyle) -> Self {
        var copy = self
        copy.stylesheet = stylesheet.rule(selector, style: style)
        return copy
    }

    public func body(_ style: BookStyle) -> Self { rule(.body, style) }
    public func chapterTitle(_ style: BookStyle) -> Self { rule(.element("h1"), style) }
    public func illustration(_ style: BookStyle) -> Self { rule(.class("illustration"), style) }

    public static let minimal = Self().body(BookStyle().lineHeight(1.4)).illustration(
        BookStyle().maxWidth(.percent(100))
    )
    public static let classic = minimal.body(BookStyle().fontFamily("Georgia").textAlignment(.justify).hyphens(.auto))
        .chapterTitle(BookStyle().textAlignment(.center).fontSize(.em(1.6)))
    public static let lightNovel = minimal.body(BookStyle().lineHeight(1.6).lineBreak(.strict))
        .chapterTitle(BookStyle().textAlignment(.center))
        .rule(.raw(".titlepage, .credits, .dedication"), BookStyle().textAlignment(.center))
        .rule(.raw(".titlepage .cover"), BookStyle().maxWidth(.percent(100)).maxHeight(.vh(70)).objectFit(.contain))
        .rule(.raw(".titlepage .title"), BookStyle().fontSize(.em(1.6)).bold())
        .illustration(BookStyle().display(.block).margin(.horizontal, .auto).objectFit(.contain))
    public static let manga = Self().body(BookStyle().margin(.all, .px(0)).padding(.all, .px(0)))
        .illustration(BookStyle().display(.block).width(.percent(100)).objectFit(.contain))
}
