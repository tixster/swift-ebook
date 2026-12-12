import EBOOK
import Foundation
import Testing

/// Set EBOOK_BENCHMARK to a local book path. Run separately with --filter benchmarkBookReader.
@Test(.enabled(if: ProcessInfo.processInfo.environment["EBOOK_BENCHMARK"] != nil))
func benchmarkBookReader() throws {
    let path = try #require(ProcessInfo.processInfo.environment["EBOOK_BENCHMARK"])
    let url = URL(fileURLWithPath: path)
    let clock = ContinuousClock()
    let start = clock.now
    let reader = try EBOOK.Reader(contentsOf: url, options: .init(cacheBytes: 8 * 1024 * 1024))
    let open = start.duration(to: clock.now)
    var characters = 0
    let scan = try clock.measure {
        for index in 0..<reader.chapters.count {
            characters += try reader.chapters.chapter(at: index).plainText().count
        }
    }
    let images = try reader.resources(matching: .images)
    let read = try clock.measure {
        for image in images { _ = try image.data() }
    }
    #expect(reader.cachedBytes <= 8 * 1024 * 1024)
    print("Reader \(reader.chapters.count) chapters, \(characters) characters, \(images.count) images")
    print("Reader open \(open), text \(scan), images \(read), cached bytes \(reader.cachedBytes)")
}
