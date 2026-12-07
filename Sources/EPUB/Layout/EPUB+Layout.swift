extension EPUB {
    /// How page content is laid out in the reading system.
    public enum Layout: String, Sendable {
        /// Allows the reading system to reflow the content.
        case reflowable
        /// Declares a fixed layout with pre-paginated content.
        case prePaginated = "pre-paginated"
    }

    /// Orientation requested for an EPUB rendition.
    public enum Orientation: String, Sendable {
        /// Allows the reading system to choose.
        case auto
        /// Prefers portrait orientation.
        case portrait
        /// Prefers landscape orientation.
        case landscape
    }

    /// When a reading system may display a synthetic spread.
    public enum Spread: String, Sendable {
        /// Allows the reading system to choose.
        case auto
        /// Permits a synthetic spread in landscape orientation only.
        case landscape
        /// Permits a synthetic spread in either orientation.
        case both
        /// Displays one page at a time without synthetic spreads.
        case singlePage = "none"
        /// The deprecated EPUB value, still recognized in existing publications.
        case portrait
    }

    /// Where a spine item is placed within a spread.
    public enum PagePlacement: String, Sendable {
        /// Aligns or places the content on the left.
        case left
        /// Aligns or places the content on the right.
        case right
        /// Centers the content.
        case center
    }

    /// Direction in which the reader advances between pages.
    public enum PageProgressionDirection: String, Sendable {
        /// Pages progress from left to right.
        case leftToRight = "ltr"
        /// Pages progress from right to left.
        case rightToLeft = "rtl"
        /// Uses the reading system’s default page progression.
        case `default`
    }

    /// A rendition declared in package metadata or as overrides on a spine item.
    /// Nil fields leave the setting to inheritance and EPUB defaults.
    public struct Rendition: Equatable, Sendable {
        public let layout: Layout?
        public let orientation: Orientation?
        public let spread: Spread?

        /// Creates a `Rendition` value.
        ///
        /// - Parameters:
        ///   - layout: Default rendition layout, reflowable or fixed.
        ///   - orientation: Preferred reading-system orientation.
        ///   - spread: Conditions under which the reading system should display a spread.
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

    /// Controls when fixed-layout dimensions are checked.
    public enum FixedLayoutValidation: Sendable {
        /// Read the dimensions only on request or when writing the book.
        case onDemand
        /// Check dimensions during opening. Strict mode rejects an invalid document.
        case onOpen
    }

    public struct XHTMLViewport: Equatable, Sendable {
        /// Width or height of an XHTML viewport.
        public enum Dimension: Equatable, Sendable {
            /// An explicit dimension in CSS pixels.
            case pixels(Double)
            /// Matches the width or height of the reading system's viewport on this axis.
            case device
        }

        public let width: Dimension
        public let height: Dimension

        /// Creates a `XHTMLViewport` value.
        ///
        /// - Parameters:
        ///   - width: Viewport width in pixels or the reading system’s device width.
        ///   - height: Viewport height in pixels or the reading system’s device height.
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

        /// Creates a `SVGViewBox` value.
        ///
        /// - Parameters:
        ///   - minX: Minimum x-coordinate of the SVG view box.
        ///   - minY: Minimum y-coordinate of the SVG view box.
        ///   - width: Width of the SVG coordinate rectangle in user units.
        ///   - height: Height of the SVG coordinate rectangle in user units.
        public init(minX: Double, minY: Double, width: Double, height: Double) {
            self.minX = minX
            self.minY = minY
            self.width = width
            self.height = height
        }
    }

    /// Dimensions extracted from an XHTML viewport or SVG view box.
    public enum FixedLayoutDimensions: Equatable, Sendable {
        /// Viewport dimensions for an XHTML document.
        case xhtml(XHTMLViewport)
        /// View-box dimensions for an SVG document.
        case svg(SVGViewBox)
    }

    /// Resolves the layout of a spine item using the declarations of this package.
    ///
    /// - Parameters:
    ///   - item: Spine item whose effective settings or dimensions are requested.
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
