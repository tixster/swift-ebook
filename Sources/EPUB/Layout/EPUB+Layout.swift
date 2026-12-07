extension EPUB {
    public enum Layout: String, Sendable {
        case reflowable
        case prePaginated = "pre-paginated"
    }

    public enum Orientation: String, Sendable {
        case auto, portrait, landscape
    }

    public enum Spread: String, Sendable {
        case auto, landscape, both
        case singlePage = "none"
        /// The deprecated EPUB value, still recognized in existing publications.
        case portrait
    }

    public enum PagePlacement: String, Sendable {
        case left, right, center
    }

    public enum PageProgressionDirection: String, Sendable {
        case leftToRight = "ltr"
        case rightToLeft = "rtl"
        case `default`
    }

    /// A rendition declared in package metadata or as overrides on a spine item.
    /// Nil fields leave the setting to inheritance and EPUB defaults.
    public struct Rendition: Equatable, Sendable {
        public let layout: Layout?
        public let orientation: Orientation?
        public let spread: Spread?

        public init(layout: Layout? = nil, orientation: Orientation? = nil, spread: Spread? = nil) {
            self.layout = layout
            self.orientation = orientation
            self.spread = spread
        }
    }

    /// The rendition of a spine item after applying its overrides and EPUB defaults.
    public struct EffectiveRendition: Equatable, Sendable {
        public let layout: Layout
        public let orientation: Orientation
        public let spread: Spread
        public let pagePlacement: PagePlacement?
        public let pageProgressionDirection: PageProgressionDirection
    }

    public enum FixedLayoutValidation: Sendable {
        /// Read the dimensions only on request or when writing the book.
        case onDemand
        /// Check dimensions during opening. Strict mode rejects an invalid document.
        case onOpen
    }

    public struct XHTMLViewport: Equatable, Sendable {
        public enum Dimension: Equatable, Sendable {
            case pixels(Double)
            /// Matches the width or height of the reading system's viewport on this axis.
            case device
        }

        public let width: Dimension
        public let height: Dimension

        public init(width: Dimension, height: Dimension) {
            self.width = width
            self.height = height
        }
    }

    public struct SVGViewBox: Equatable, Sendable {
        public let minX: Double
        public let minY: Double
        public let width: Double
        public let height: Double

        public init(minX: Double, minY: Double, width: Double, height: Double) {
            self.minX = minX
            self.minY = minY
            self.width = width
            self.height = height
        }
    }

    public enum FixedLayoutDimensions: Equatable, Sendable {
        case xhtml(XHTMLViewport)
        case svg(SVGViewBox)
    }

    /// Resolves the layout of a spine item using the declarations of this package.
    public func effectiveRendition(for item: SpineItem) -> EffectiveRendition {
        let local = version == .epub3 ? item.rendition : Rendition()
        let placement = version == .epub3 ? item.pagePlacement : nil
        return EffectiveRendition(
            layout: local.layout ?? rendition.layout ?? .reflowable,
            orientation: local.orientation ?? rendition.orientation ?? .auto,
            spread: placement == .center ? .singlePage : (local.spread ?? rendition.spread ?? .auto),
            pagePlacement: placement,
            pageProgressionDirection: pageProgressionDirection ?? .default
        )
    }
}
