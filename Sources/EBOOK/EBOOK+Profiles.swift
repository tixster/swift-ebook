public import EBOOKCore
public import EPUB

#if canImport(FoundationEssentials)
    public import FoundationEssentials
#else
    public import Foundation
#endif

extension EBOOK {
    public enum StartPage: Sendable, Equatable { case chapter(String) }
    public enum ScrollAxis: String, Sendable { case vertical, horizontal, `default` }

    /// Selects EPUB 3 output conventions and opt-in distribution checks.
    public enum EPUBProfile: Equatable, Sendable {
        case standard, kindle, kobo, googlePlayBooks
        case appleBooks(specifiedFonts: Bool? = nil, startPage: StartPage? = nil, scrollAxis: ScrollAxis? = nil)
        public static var appleBooks: Self { .appleBooks() }
        /// All four store profiles with default settings. Explicit Apple Books options can be added separately.
        case universal
    }

    public enum AppleSetting: Equatable, Sendable { case specifiedFonts, startPage, scrollAxis }

    public enum ProfileIssue: Equatable, Sendable {
        case conflictingAppleSetting(AppleSetting)
        case missingCover
        case missingStartPage(String)
        case unspecifiedEmbeddedFonts
        case oversizedImage(String, width: Int, height: Int)
        case unknownImageSize(String)
        case unsupportedImage(String)
        case nonPreferredImage(String)
        case scriptedContent(String)
        case oversizedArchive(bytes: Int)
        case brokenLink(LinkDiagnostic)
    }

    private static let appleVocabulary = "http://vocabulary.itunes.apple.com/rdf/ibooks/vocabulary-extensions-1.0/"

    public struct ProfileError: Error, Equatable, Sendable {
        public let issues: [ProfileIssue]
    }

    /// Resolve settings once before generating metadata, navigation and the spine.
    struct EPUBProfiles {
        private(set) var apple = false
        private(set) var kindle = false
        private(set) var kobo = false
        private(set) var google = false
        private(set) var specifiedFonts: Bool?
        var startPage: StartPage?
        private(set) var scrollAxis: ScrollAxis?
        private(set) var conflicts: [ProfileIssue] = []

        var isStandard: Bool { !apple && !kindle && !kobo && !google }

        init(_ profiles: [EPUBProfile]) {
            var fonts: [Bool] = []
            var starts: [StartPage] = []
            var axes: [ScrollAxis] = []
            for profile in profiles {
                switch profile {
                case .standard: continue
                case .kindle: kindle = true
                case .kobo: kobo = true
                case .googlePlayBooks: google = true
                case .universal:
                    apple = true
                    kindle = true
                    kobo = true
                    google = true
                case let .appleBooks(font, start, axis):
                    apple = true
                    if let font { fonts.append(font) }
                    if let start { starts.append(start) }
                    if let axis { axes.append(axis) }
                }
            }
            func merged<Value: Equatable>(_ values: [Value], _ setting: AppleSetting) -> Value? {
                guard let first = values.first else { return nil }
                guard values.allSatisfy({ $0 == first }) else {
                    conflicts.append(.conflictingAppleSetting(setting))
                    return nil
                }
                return first
            }
            specifiedFonts = merged(fonts, .specifiedFonts)
            startPage = merged(starts, .startPage)
            scrollAxis = merged(axes, .scrollAxis)
        }
    }

    /// Export EPUB 3. Missing covers, unreadable image dimensions and nonpreferred image types are advisory.
    public func epub(profile: EPUBProfile, allowingIssues: Bool = false, modifiedAt: Date = .now) throws -> EPUB {
        try epub(profiles: [profile], allowingIssues: allowingIssues, modifiedAt: modifiedAt)
    }

    /// Combine profiles in one publication. Conflicting explicit settings always prevent export.
    public func epub(profiles: [EPUBProfile], allowingIssues: Bool = false, modifiedAt: Date = .now) throws -> EPUB {
        let options = EPUBProfiles(profiles)
        guard options.conflicts.isEmpty else { throw ProfileError(issues: options.conflicts) }
        if options.isStandard { return try epub(modifiedAt: modifiedAt) }
        let source = try resolvingResources()
        let output = try source.profileOutput(options, modifiedAt: modifiedAt)
        if !allowingIssues {
            let issues = try source.profileIssues(options, output: output).filter {
                switch $0 {
                case .missingCover, .nonPreferredImage, .unknownImageSize: false
                default: true
                }
            }
            if !issues.isEmpty { throw ProfileError(issues: issues) }
        }
        return output
    }

    private func profileOutput(_ options: EPUBProfiles, modifiedAt: Date) throws -> EPUB {
        var copy = self
        func set(_ name: String, _ value: String) throws {
            if let uri = copy.metadata.vocabularies["ibooks"], uri != Self.appleVocabulary {
                throw Failure.invalidMetadata("ibooks")
            }
            copy.metadata.vocabularies["ibooks"] = Self.appleVocabulary
            copy.metadata.additional.removeAll { $0.kind == .property && $0.name == name }
            copy.metadata.additional.append(.init(name, value: value, kind: .property))
        }
        if let fonts = options.specifiedFonts {
            try set("ibooks:specified-fonts", String(fonts))
        } else if options.apple && resources.contains(where: { $0.mediaType.isFont }) {
            try set("ibooks:specified-fonts", "true")
        }
        if let axis = options.scrollAxis { try set("ibooks:scroll-axis", axis.rawValue) }
        return try copy.exportEPUB(version: .epub3, modifiedAt: modifiedAt, profiles: options)
    }

    func addProfileLandmarks(_ options: EPUBProfiles, navigation: inout Element, path: String) throws {
        var entries: [Node] = []
        func add(_ label: String, type: String, href: String) {
            let link = Element(.a, text: label, attributes: ["epub:type": type, "href": href])
            entries.append(.element(.init(.li, children: [.element(link)])))
        }
        if case let .chapter(id) = options.startPage {
            guard let doc = documents.first(where: { $0.id == id && $0.readingOrder == .linear }) else {
                throw Failure.unknownDocument(id)
            }
            navigation.attributes[.epubPrefix] = "ibooks: " + Self.appleVocabulary
            add(
                doc.title,
                type: "bodymatter ibooks:reader-start-page",
                href: PublicationURL.href(for: doc.path, relativeTo: path)
            )
        }
        if options.kindle {
            add(metadata.title ?? "Contents", type: "toc", href: PublicationURL.href(for: path))
        }
        guard !entries.isEmpty else { return }
        let landmarks = Element(
            .nav,
            attributes: ["epub:type": "landmarks", "hidden": "hidden"],
            children: [.element(.init(.ol, children: entries))]
        )
        navigation[child: .body]?.children.append(.element(landmarks))
    }

    /// Checks selected store requirements and generated links. Does not submit or modify the book.
    public func validate(for profile: EPUBProfile) throws -> [ProfileIssue] {
        try validate(for: [profile])
    }

    /// Check one combined output, reporting shared diagnostics only once.
    public func validate(for profiles: [EPUBProfile]) throws -> [ProfileIssue] {
        var options = EPUBProfiles(profiles)
        var issues = options.conflicts
        let book = try resolvingResources()
        if case let .chapter(id) = options.startPage,
            !book.documents.contains(where: { $0.id == id && $0.readingOrder == .linear })
        {
            issues.append(.missingStartPage(id))
            options.startPage = nil
        }
        let output = try book.profileOutput(options, modifiedAt: .now)
        return issues + (try book.profileIssues(options, output: output))
    }

    private func profileIssues(_ profiles: EPUBProfiles, output: EPUB) throws -> [ProfileIssue] {
        var issues: [ProfileIssue] = []
        if coverResourceID == nil && !profiles.isStandard { issues.append(.missingCover) }
        if profiles.specifiedFonts == false, resources.contains(where: { $0.mediaType.isFont }) {
            issues.append(.unspecifiedEmbeddedFonts)
        }
        for asset in resources where asset.mediaType.isImage {
            guard case let .file(_, data) = asset.source else { continue }
            let type = asset.mediaType
            lazy var info = ImageInfo(data: data)
            if profiles.apple && !type.isVector {
                if let info {
                    if info.width > 5_600_000 / info.height {
                        issues.append(.oversizedImage(asset.id, width: info.width, height: info.height))
                    }
                } else {
                    issues.append(.unknownImageSize(asset.id))
                }
            }
            if profiles.kindle && ![MediaType.jpeg, .png].contains(type) {
                issues.append(.nonPreferredImage(asset.id))
            }
            if profiles.google
                && (![MediaType.jpeg, .png, .svg, .gif].contains(type)
                    || (type == .gif && info?.isAnimated == true))
            {
                issues.append(.unsupportedImage(asset.id))
            }
        }
        issues += output.linkDiagnostics().map(ProfileIssue.brokenLink)
        if profiles.kobo {
            let size = try output.data().count
            if size > 100_000_000 { issues.append(.oversizedArchive(bytes: size)) }
        }
        if profiles.google {
            for resource in output.resources
            where resource.properties.contains("scripted") || resource.publicationMediaType.isScript {
                issues.append(.scriptedContent(resource.id))
            }
        }
        return issues
    }
}
