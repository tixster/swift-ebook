public import EBOOKCore

extension EPUB {
    /// The version declared in the OPF package document.
    public enum Version: String, Sendable {
        case epub2 = "2.0"
        case epub3 = "3.0"
    }

    public enum ReadingMode: Sendable {
        case strict
        case recovery
    }

    public enum LinkValidation: Sendable {
        /// Keep content access lazy. Call `linkDiagnostics()` to scan links, or write the EPUB to validate them.
        case onDemand
        /// Scan local links at opening time. Strict reading rejects a book with link issues.
        case onOpen
    }

    public struct Diagnostic: Equatable, Sendable {
        public enum Code: Equatable, Sendable {
            case missingMetadata
            case invalidManifestItem
            case duplicateManifestItem
            case invalidFallback
            case fallbackCycle
            case missingResource
            case missingNavigationDocument
            case missingSpine
            case unresolvedSpineItem
            case invalidRendition
            case conflictingRendition
            case missingFixedLayoutDimensions
            case invalidFixedLayoutDimensions
            case invalidFixedLayoutResource
            case invalidMediaOverlayAssociation
            case invalidMediaOverlayMetadata
            case missingMediaOverlayDuration
            case invalidMediaOverlayDuration
            case invalidMediaOverlayDocument
            case invalidMediaOverlayReference
            case missingMediaOverlayAnchor
            case invalidMediaOverlayClock
            case invalidPageList
            case invalidPageReference
            case invalidPackageCollection
            case invalidLandmarks
            case invalidLandmark
        }

        public let code: Code
        public let context: String
    }

    public enum Failure: Error, Equatable {
        case invalidMimetype
        case duplicateArchivePath(String)
        case missingArchiveEntry(String)
        case archiveChecksumMismatch(String)
        case invalidXML(path: String, line: Int, column: Int)
        case invalidContainer
        case packageNotInContainer(String)
        case invalidPackage(String)
        case unsupportedVersion(String?)
        case invalidBook([Diagnostic])
        case invalidLinks([LinkDiagnostic])
        case invalidReplacementTitle
        case unknownResource(String)
        case remoteResource(String)
        case encryptedResource(String)
        case invalidObfuscatedFont(String)
        case fontObfuscationUnavailable(String)
        case invalidNavigationDocument
        case signedPublication
        case invalidArchiveOutput
    }
}
