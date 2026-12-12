/// ZIP member compression for EPUB and zipped FictionBook output.
public enum PublicationCompression: Sendable, Equatable {
    /// Store the original bytes without compression.
    case stored
    /// Compress eligible entries with Deflate.
    case deflate
}
