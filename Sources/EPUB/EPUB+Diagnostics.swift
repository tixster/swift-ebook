public import EBOOKCore

extension EPUB {
    /// The version declared in the OPF package document.
    public enum Version: String, Sendable {
        /// EPUB 2.0, which uses an NCX for navigation.
        case epub2 = "2.0"
        /// EPUB 3.0, which uses an XHTML navigation document.
        case epub3 = "3.0"
    }

    /// Controls how reading handles recoverable validation issues.
    public enum ReadingMode: Sendable {
        /// Rejects detected EPUB validation issues when the corresponding checks run.
        case strict
        /// Opens a recoverable EPUB and exposes detected issues through diagnostics.
        case recovery
    }

    /// Controls when internal links are checked.
    public enum LinkValidation: Sendable {
        /// Keep content access lazy. Call `linkDiagnostics()` to scan links, or write the EPUB to validate them.
        case onDemand
        /// Scan local links at opening time. Strict reading rejects a book with link issues.
        case onOpen
    }

    public struct Diagnostic: Equatable, Sendable {
        /// Identifies the issue described by a diagnostic.
        public enum Code: Equatable, Sendable {
            /// Required package metadata is missing.
            case missingMetadata
            /// A manifest item has invalid or incomplete attributes.
            case invalidManifestItem
            /// A manifest item duplicates an identifier or resource path.
            case duplicateManifestItem
            /// A manifest fallback reference is invalid.
            case invalidFallback
            /// The fallback chain loops back to an item it already visits.
            case fallbackCycle
            /// The referenced publication resource is absent.
            case missingResource
            /// The navigation document is missing.
            case missingNavigationDocument
            /// The EPUB 3 table of contents was recovered from the NCX at the diagnostic's archive path.
            case navigationFallbackToNCX
            /// The OPF package has no spine.
            case missingSpine
            /// A spine item does not resolve to a manifest resource.
            case unresolvedSpineItem
            /// A rendition setting is unsupported or malformed.
            case invalidRendition
            /// Rendition settings declare incompatible values.
            case conflictingRendition
            /// A fixed-layout resource is missing its viewport or view box.
            case missingFixedLayoutDimensions
            /// A fixed-layout resource has malformed dimensions.
            case invalidFixedLayoutDimensions
            /// The spine resource does not support fixed-layout dimensions.
            case invalidFixedLayoutResource
            /// A resource is associated with an invalid media-overlay item.
            case invalidMediaOverlayAssociation
            /// An OPF media-overlay metadata entry is malformed.
            case invalidMediaOverlayMetadata
            /// A required playback duration was omitted.
            case missingMediaOverlayDuration
            /// A declared playback duration is invalid.
            case invalidMediaOverlayDuration
            /// The SMIL document does not meet media-overlay requirements.
            case invalidMediaOverlayDocument
            /// A SMIL text or audio reference is invalid or unresolved.
            case invalidMediaOverlayReference
            /// A SMIL text target has no matching anchor.
            case missingMediaOverlayAnchor
            /// A SMIL timing value cannot be read as a valid clock value.
            case invalidMediaOverlayClock
            /// The page-list navigation structure is malformed.
            case invalidPageList
            /// A page-list entry has an invalid label or target.
            case invalidPageReference
            /// An OPF collection has an invalid structure or reference.
            case invalidPackageCollection
            /// The landmarks navigation structure is malformed.
            case invalidLandmarks
            /// A landmark has an invalid role, label, or target.
            case invalidLandmark
        }

        public let code: Code
        public let context: String
    }

    /// Errors the operation can report.
    public enum Failure: Error, Equatable {
        /// The EPUB mimetype entry is missing or invalid.
        case invalidMimetype
        /// Multiple entries use the same path inside the EPUB archive.
        case duplicateArchivePath(String)
        /// The specified EPUB archive entry is missing.
        case missingArchiveEntry(String)
        /// An archive entry failed its checksum check.
        case archiveChecksumMismatch(String)
        /// The XML could not be parsed.
        case invalidXML(path: String, line: Int, column: Int)
        /// The EPUB container metadata is missing or malformed.
        case invalidContainer
        /// The selected package path is not listed in the EPUB container.
        case packageNotInContainer(String)
        /// The OPF package is invalid.
        case invalidPackage(String)
        /// The declared EPUB version cannot be read by this library.
        case unsupportedVersion(String?)
        /// The publication failed validation. The associated diagnostics explain the issues.
        case invalidBook([Diagnostic])
        /// The publication contains invalid links. The associated diagnostics identify them.
        case invalidLinks([LinkDiagnostic])
        /// The replacement title cannot be applied.
        case invalidReplacementTitle
        /// The requested resource was not found.
        case unknownResource(String)
        /// The requested resource is hosted externally and has no local archive bytes.
        case remoteResource(String)
        /// The requested resource is encrypted and its clear bytes are unavailable.
        case encryptedResource(String)
        /// The font could not be read using the declared obfuscation algorithm.
        case invalidObfuscatedFont(String)
        /// The requested font obfuscation is unavailable for the resource or build configuration.
        case fontObfuscationUnavailable(String)
        /// The navigation document could not be parsed or is structurally invalid.
        case invalidNavigationDocument
        /// The publication has a signature that prevents the requested modification.
        case signedPublication
        /// The publication could not be written to the archive.
        case invalidArchiveOutput
    }
}
