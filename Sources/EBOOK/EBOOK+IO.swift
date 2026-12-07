import EPUB
public import FB2
public import Foundation

extension EBOOK {
    public enum Format: Sendable {
        case epub
        case fb2(FB2.Container = .xml)
    }

    public init(contentsOf url: URL, as format: Format) throws {
        switch format {
        case .epub: try self.init(epub: EPUB(contentsOf: url))
        case .fb2: try self.init(fb2: FB2(contentsOf: url))
        }
    }

    public init(data: Data, as format: Format) throws {
        switch format {
        case .epub: try self.init(epub: EPUB(data: data))
        case .fb2: try self.init(fb2: FB2(data: data))
        }
    }

    public func data(as format: Format) throws -> Data {
        switch format {
        case .epub: try epub().data()
        case let .fb2(container): try fb2().data(container: container)
        }
    }

    public func write(to url: URL, as format: Format) throws {
        switch format {
        case .epub: try epub().write(to: url)
        case let .fb2(container): try fb2().write(to: url, container: container)
        }
    }
}
