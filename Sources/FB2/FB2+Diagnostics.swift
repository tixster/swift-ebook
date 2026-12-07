public import EBOOKCore

extension FB2 {
    public enum ReadingMode: Sendable {
        /// Rejects the document when any implemented conformance check fails.
        case strict
        /// Returns a well-formed FB2 document and the conformance issues it contains.
        case recovery
    }

    public struct Diagnostic: Equatable, Sendable {
        public enum Code: Equatable, Sendable {
            case missingElement
            case invalidTitle
            case invalidBinary
            case duplicateBinaryID
            case duplicateContentID
            case unresolvedImage
            case invalidBlockStructure
            case invalidBlockAttribute
        }

        public let code: Code
        public let path: String
        public let reference: String?
    }

    public enum Failure: Error, Equatable {
        case invalidXML(line: Int, column: Int)
        case unsupportedXMLEntityDeclaration(line: Int, column: Int)
        case notFictionBook
        case invalidBook([Diagnostic])
        case invalidLinks([LinkDiagnostic])
        case invalidReplacementTitle
        case unknownResource(String)
        case invalidResource(String)
        case noBookInArchive
        case archiveSelectionRequired([String])
        case archiveEntryNotFound(String)
        case duplicateArchiveEntry(String)
        case archiveChecksumMismatch(String)
        case archiveEntryRequiresZIP
        case invalidArchiveOutput
        case unknownSection(SectionLocation)
        case unexpectedSectionBlock(section: SectionLocation, index: Int, expectedElement: String)
    }
}
