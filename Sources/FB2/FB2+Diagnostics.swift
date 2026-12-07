public import EBOOKCore

extension FB2 {
    /// Controls how reading handles recoverable validation issues.
    public enum ReadingMode: Sendable {
        /// Rejects the document when any implemented conformance check fails.
        case strict
        /// Returns a well-formed FB2 document and the conformance issues it contains.
        case recovery
    }

    public struct Diagnostic: Equatable, Sendable {
        /// Identifies the issue described by a diagnostic.
        public enum Code: Equatable, Sendable {
            /// A required element is absent.
            case missingElement
            /// The title is invalid or empty.
            case invalidTitle
            /// An embedded binary is malformed.
            case invalidBinary
            /// Multiple embedded binaries use the same identifier.
            case duplicateBinaryID
            /// Multiple content elements use the same identifier.
            case duplicateContentID
            /// The image reference cannot be resolved.
            case unresolvedImage
            /// The structure of a content block violates FictionBook requirements.
            case invalidBlockStructure
            /// A content block has an invalid attribute.
            case invalidBlockAttribute
        }

        public let code: Code
        public let path: String
        public let reference: String?
    }

    /// Errors the operation can report.
    public enum Failure: Error, Equatable {
        /// The XML could not be parsed.
        case invalidXML(line: Int, column: Int)
        /// The XML declares an unsupported entity.
        case unsupportedXMLEntityDeclaration(line: Int, column: Int)
        /// The XML root is not a FictionBook document.
        case notFictionBook
        /// The publication failed validation. The associated diagnostics explain the issues.
        case invalidBook([Diagnostic])
        /// The publication contains invalid links. The associated diagnostics identify them.
        case invalidLinks([LinkDiagnostic])
        /// The replacement title cannot be applied.
        case invalidReplacementTitle
        /// The requested resource was not found.
        case unknownResource(String)
        /// The resource is malformed or missing a required field.
        case invalidResource(String)
        /// The ZIP archive has no FictionBook entry.
        case noBookInArchive
        /// The archive contains multiple candidate books and requires an explicit selection.
        case archiveSelectionRequired([String])
        /// The selected ZIP entry does not exist.
        case archiveEntryNotFound(String)
        /// Multiple ZIP entries use the same entry path.
        case duplicateArchiveEntry(String)
        /// An archive entry failed its checksum check.
        case archiveChecksumMismatch(String)
        /// An entry selection was supplied for non-ZIP input.
        case archiveEntryRequiresZIP
        /// The publication could not be written to the archive.
        case invalidArchiveOutput
        /// The selected FictionBook section was not found.
        case unknownSection(SectionLocation)
        /// The selected block does not have the expected element kind.
        case unexpectedSectionBlock(section: SectionLocation, index: Int, expectedElement: String)
    }
}
