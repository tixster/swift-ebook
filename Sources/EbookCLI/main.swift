import ArgumentParser
import EBOOK

#if canImport(FoundationEssentials)
    import FoundationEssentials
#else
    import Foundation
#endif

struct Ebook: ParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "ebook",
        abstract: "Read and edit EPUB, FB2, Markdown and CBZ books.",
        subcommands: [
            Info.self, Convert.self, Validate.self, Repair.self, Optimize.self, Typography.self,
            Search.self, Merge.self, Split.self, Extract.self, Diff.self,
        ]
    )
}

enum OutputFormat: String, ExpressibleByArgument, CaseIterable {
    case epub, fb2
    case zip = "fb2.zip"
    case md, markdown, cbz
    var format: EBOOK.Format? { EBOOK.Format(filename: "book." + rawValue) }
}

struct Input: ParsableArguments {
    @Argument(help: "Input publication or Markdown directory with images/.") var file: String
    var url: URL { URL(fileURLWithPath: file) }
    func read() throws -> EBOOK { try EBOOK(contentsOf: url) }
    var outputExtension: String {
        if url.hasDirectoryPath { return "md" }
        return file.lowercased().hasSuffix(".fb2.zip") ? "fb2.zip" : url.pathExtension
    }
    var stem: String {
        url.hasDirectoryPath
            ? url.path
            : file.lowercased().hasSuffix(".fb2.zip") ? String(file.dropLast(8)) : url.deletingPathExtension().path
    }
}

struct Output: ParsableArguments {
    @Option(name: .shortAndLong, help: "New output path. The extension selects the format.") var output: String
    func save(_ book: EBOOK) throws { try write(book, to: output) }
}

func write(_ book: EBOOK, to path: String) throws {
    let output = URL(fileURLWithPath: path)
    guard output.hasDirectoryPath || EBOOK.Format(filename: path) != nil else {
        throw ValidationError("Unknown output extension. Use epub, fb2, fb2.zip, md or cbz.")
    }
    try printExport(book.export(to: output), path: path)
}

func printExport(_ warnings: [EBOOK.ConversionWarning], path: String) {
    for warning in warnings {
        if warning == .illustrationsOnly {
            print("CBZ export keeps only raster illustrations in reading order.")
        } else {
            print("Warning: \(warning)")
        }
    }
    print(path)
}

struct Info: ParsableCommand {
    static let configuration = CommandConfiguration(abstract: "Show publication metadata and statistics.")
    @OptionGroup var input: Input
    func run() throws {
        let book = try input.read()
        print(book.metadata.title ?? input.file)
        print("Authors:", book.metadata.authors.joined(separator: ", "))
        print("Language:", book.metadata.language ?? "und")
        print("Chapters:", book.chapters.count, "Words:", book.statistics.wordCount, "Resources:", book.resources.count)
    }
}

struct Convert: ParsableCommand {
    static let configuration = CommandConfiguration(abstract: "Convert a book. CBZ retains only raster illustrations.")
    @OptionGroup var input: Input
    @Option(help: "Destination format.") var to: OutputFormat?
    @Flag(help: "Write one Markdown file per chapter and relative images in a new directory.")
    var splitChapters = false
    @Option(
        help: "Markdown chapter boundaries: automatic, reading-order or table-of-contents.",
        transform: { value in
            guard let strategy = EBOOK.ChapterSplittingStrategy(rawValue: value) else {
                throw ValidationError("Use automatic, reading-order or table-of-contents.")
            }
            return strategy
        }
    )
    var chapterSplitting: EBOOK.ChapterSplittingStrategy?
    @Option(name: .shortAndLong, help: "Output path. Defaults to the input stem with the new extension.") var output:
        String?
    func run() throws {
        if splitChapters || output?.hasSuffix("/") == true {
            guard to == nil || to?.format == .markdown else {
                throw ValidationError("--split-chapters requires Markdown output.")
            }
            let directory = URL(fileURLWithPath: output ?? input.stem + "-markdown", isDirectory: true)
            try input.read().writeMarkdownDirectory(to: directory, splitting: chapterSplitting ?? .automatic)
            print(directory.path)
            return
        }
        guard to != nil || output != nil else { throw ValidationError("Supply --to or --output.") }
        let path = output ?? input.stem + "." + (to?.rawValue ?? "")
        guard let format = EBOOK.Format(filename: path) else {
            throw ValidationError("Use epub, fb2, fb2.zip, md, cbz or a directory ending in /.")
        }
        if let to, format != to.format {
            throw ValidationError("Output extension conflicts with --to.")
        }
        let destination = URL(fileURLWithPath: path)
        if let chapterSplitting {
            guard format == .markdown else { throw ValidationError("--chapter-splitting requires Markdown output.") }
            let book = try input.read().resolvingResources()
            try Data(book.markdown(splitting: chapterSplitting).utf8).write(
                to: destination,
                options: .withoutOverwriting
            )
            print(path)
        } else {
            try printExport(EBOOK.convert(from: input.url, to: destination), path: path)
        }
    }
}

func report(_ book: EBOOK) -> Bool {
    let result = book.validate()
    for issue in result.issues {
        print(issue.severity.rawValue, issue.code.rawValue, issue.documentID ?? "-", issue.message)
    }
    print("\(result.issues.count) issues")
    return result.isValid
}

struct Validate: ParsableCommand {
    static let configuration = CommandConfiguration(
        abstract: "Check structure, links and content. Errors exit with status 1."
    )
    @OptionGroup var input: Input
    func run() throws { if try !report(input.read()) { throw ExitCode.failure } }
}

struct Repair: ParsableCommand {
    static let configuration = CommandConfiguration(
        abstract: "Fill missing titles, language and navigation, then report remaining issues."
    )
    @OptionGroup var input: Input
    @Option(name: .shortAndLong) var output: String?
    func run() throws {
        let book = try input.read().repair()
        let valid = report(book)
        let ext = input.outputExtension
        try write(book, to: output ?? input.stem + ".repaired." + ext)
        if !valid { throw ExitCode.failure }
    }
}

struct Optimize: ParsableCommand {
    static let configuration = CommandConfiguration(abstract: "Deduplicate assets and clean markup.")
    @OptionGroup var input: Input
    @Option(name: .shortAndLong) var output: String?
    func run() throws {
        let result = try input.read().optimized(options: [.deduplicateResources, .cleanMarkup])
        let ext = input.outputExtension
        try write(result.book, to: output ?? input.stem + ".optimized." + ext)
        print("Uncompressed bytes saved:", result.report.savedBytes)
        if !result.report.blockers.isEmpty { print("Skipped asset changes:", result.report.blockers) }
    }
}

struct Typography: ParsableCommand {
    static let configuration = CommandConfiguration(abstract: "Normalize punctuation and spacing in prose.")
    @OptionGroup var input: Input
    @OptionGroup var destination: Output
    @Option(help: "Language tag, e.g. ru or en. Defaults to the book language.") var language: String?
    func run() throws {
        try destination.save(input.read().typography(language: language.map(LanguageTag.init(rawValue:))))
    }
}

struct Search: ParsableCommand {
    static let configuration = CommandConfiguration(abstract: "Find text in linear chapters.")
    @OptionGroup var input: Input
    @Argument var query: String
    @Flag(name: .shortAndLong) var ignoreCase = false
    func run() throws {
        for hit in try input.read().search(query, options: ignoreCase ? [.caseInsensitive] : []) {
            print("\(hit.chapterID):\(hit.locator.textOffset) \(hit.context)")
        }
    }
}

struct Merge: ParsableCommand {
    static let configuration = CommandConfiguration(abstract: "Combine volumes in argument order.")
    @Argument var files: [String]
    @OptionGroup var destination: Output
    @Option var title: String?
    func run() throws {
        var book = try EBOOK.merging(files.map { try EBOOK(contentsOf: URL(fileURLWithPath: $0)) })
        if let title { book.metadata.title = title }
        try destination.save(book)
    }
}

struct Split: ParsableCommand {
    static let configuration = CommandConfiguration(abstract: "Write numbered volumes with up to N chapters each.")
    @OptionGroup var input: Input
    @Option var every: Int
    @Option(name: .shortAndLong, help: "Output directory.") var output: String
    @Option var to: OutputFormat = .epub
    func run() throws {
        guard every > 0 else { throw ValidationError("--every must be a positive chapter count.") }
        let volumes = try input.read().splitting(by: .chapterCount(every))
        let dir = URL(fileURLWithPath: output)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        for (i, book) in volumes.enumerated() {
            try write(book, to: dir.appendingPathComponent("volume-\(i + 1).\(to.rawValue)").path)
        }
    }
}

struct Extract: ParsableCommand {
    static let configuration = CommandConfiguration(
        abstract: "Extract all images or a chapter range (one-based, inclusive)."
    )
    @OptionGroup var input: Input
    @Flag var images = false
    @Option var from: Int?
    @Option var through: Int?
    @Option(name: .shortAndLong, help: "Book path or image directory.") var output: String?
    func run() throws {
        let book = try input.read()
        if images {
            guard from == nil && through == nil else { throw ValidationError("Choose images or a chapter range.") }
            let dir = URL(fileURLWithPath: output ?? input.stem + "-images")
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            for (i, item) in try book.resources(matching: .images).enumerated() {
                let url = dir.appendingPathComponent("image-\(i + 1)." + (item.mediaType.fileExtension ?? "bin"))
                try item.data().write(to: url, options: .withoutOverwriting)
                print(url.path)
            }
        } else {
            guard let from, let through, from > 0, through >= from, let output else {
                throw ValidationError("Supply --images or --from N --through M --output FILE.")
            }
            try write(book.extract(chapters: (from - 1)..<through), to: output)
        }
    }
}

struct Diff: ParsableCommand {
    static let configuration = CommandConfiguration(abstract: "Compare two editions by chapter ID.")
    @Argument var original: String
    @Argument var revision: String
    func run() throws {
        let diff = try EBOOK(contentsOf: URL(fileURLWithPath: original)).diff(
            from: EBOOK(contentsOf: URL(fileURLWithPath: revision))
        )
        if diff.isEmpty {
            print("Identical")
            return
        }
        print("Added:", diff.addedChapters, "Removed:", diff.removedChapters, "Modified:", diff.modifiedChapters)
        print(
            "Metadata changed:",
            diff.metadataChanged,
            "Resources changed:",
            diff.resourcesChanged,
            "Order changed:",
            diff.orderChanged
        )
        for chapter in diff.modifiedParagraphs {
            for change in chapter.changes {
                switch change {
                case let .insert(index, text, _): print("+ \(chapter.chapterID):\(index + 1) \(text)")
                case let .remove(index, text, _): print("- \(chapter.chapterID):\(index + 1) \(text)")
                }
            }
        }
    }
}

Ebook.main()
