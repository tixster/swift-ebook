/// A BCP 47 language tag. The original spelling is preserved when reading or writing metadata.
public struct LanguageTag: RawRepresentable, Hashable, Sendable, ExpressibleByStringLiteral {
    public let rawValue: String

    /// Accepts any tag, including script, region, variant, and private-use subtags.
    /// The value is stored verbatim without checking the IANA language subtag registry.
    public init(rawValue: String) { self.rawValue = rawValue }

    public init(stringLiteral value: String) { self.init(rawValue: value) }

    public static let english: Self = "en"
    public static let russian: Self = "ru"
    public static let french: Self = "fr"
    public static let german: Self = "de"
    public static let spanish: Self = "es"
    public static let italian: Self = "it"
    public static let portuguese: Self = "pt"
    public static let chinese: Self = "zh"
    public static let japanese: Self = "ja"
    public static let korean: Self = "ko"
    public static let arabic: Self = "ar"
    public static let undetermined: Self = "und"
}
