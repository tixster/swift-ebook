import EBOOKCore
import EPUB
import Foundation
import Testing
import ZIPFoundation

@Test func roundTripsEPUB3LandmarksAndNestedPackageCollections() throws {
    var book = try navigationBook()
    let original = try #require(try book.landmarks())
    #expect(original.title == "Find & read")
    #expect(original.isHidden)
    #expect(original.entries.map(\.roles) == [[.bodyMatter], [.backMatter, .listOfIllustrations]])
    #expect(original.entries.map(\.href) == ["text-main.xhtml#start", "text-main.xhtml#plates"])
    let collections = book.packageCollections
    #expect(collections.first?.metadata?.entries.first?.text == "Selected resources")
    #expect(collections.first?.children.first?.links.first?.id == "plate-link")
    let nav = try #require(book.navigationDocument)
    let navigationBytes = try book.resourceData(id: nav.id)
    try book.replaceTitle(with: "Edited")
    let reopened = try EPUB(data: book.data(), linkValidation: .onOpen)
    #expect(try reopened.landmarks() == original)
    #expect(reopened.packageCollections == collections)
    #expect(try reopened.resourceData(id: nav.id) == navigationBytes)
}

@Test func validatesLandmarkTargetsAndDetectsDuplicatesAfterResolvingURLs() throws {
    let first = EPUB.Landmark(label: "Start", href: "text-main.xhtml#start", roles: [.bodyMatter])
    let alias = EPUB.Landmark(label: "Alias", href: "./text-main.xhtml#%73tart", roles: [.bodyMatter])
    #expect(throws: EPUB.Failure.self) {
        try navigationBook(landmarks: .init(entries: [first, alias]))
    }
    let missing = EPUB.Landmark(label: "Missing", href: "text-main.xhtml#missing", roles: [.cover])
    #expect(throws: EPUB.Failure.self) { try navigationBook(landmarks: .init(entries: [missing])) }
    let external = EPUB.Landmark(label: "Outside", href: "https://example.org/chapter", roles: [.bodyMatter])
    #expect(throws: EPUB.Failure.self) { try navigationBook(landmarks: .init(entries: [external])) }

    let valid = try navigationBook()
    let broken = try replacingEntry(in: valid.data(), path: "navigation.xhtml") {
        $0.replacingOccurrences(of: #"epub:type="bodymatter""#, with: "")
    }
    let recovery = try EPUB(data: broken, mode: .recovery, linkValidation: .onOpen)
    let recovered = try #require(try recovery.landmarks(mode: .recovery))
    #expect(recovered.entries.count == 1)
    #expect(try recovery.landmarkDiagnostics().map(\.code) == [.invalidLandmark])
    #expect(throws: EPUB.Failure.self) { try EPUB(data: broken, linkValidation: .onOpen) }
    #expect(throws: EPUB.Failure.self) { try recovery.data() }
}

@Test func validatesPackageCollectionLinksAndRejectsOPFIDCollisions() throws {
    #expect(throws: EPUB.Failure.self) {
        try navigationBook(packageCollections: [
            .init(
                roles: ["https://example.org/roles#related"],
                links: [
                    .init(href: "text-main.xhtml#missing")
                ]
            )
        ])
    }
    #expect(throws: EPUB.CreationError.duplicateIdentifier("main")) {
        try navigationBook(packageCollections: [
            .init(
                roles: ["https://example.org/roles#related"],
                id: "main",
                links: [
                    .init(href: "text-main.xhtml")
                ]
            )
        ])
    }
    let chapter = EPUB.XHTMLContentDocument(id: "main", title: "Main", blocks: [])
    #expect(throws: EPUB.CreationError.packageCollectionsRequireEPUB3) {
        try EPUB(
            version: .epub2,
            title: "Book",
            language: "en",
            contentDocuments: [chapter],
            packageCollections: collections
        )
    }
    #expect(throws: EPUB.CreationError.landmarksRequireEPUB3) {
        try EPUB(version: .epub2, title: "Book", language: "en", contentDocuments: [chapter], landmarks: landmarks)
    }
}

@Test func roundTripsEPUB2FallbackChainAndXMLStylesheet() throws {
    var book = try fallbackBook()
    let before = book.resources
    #expect(try book.fallbackChain(for: "drawing").map(\.id) == ["alternate", "main"])
    let xml = try #require(before.first { $0.id == "alternate" })
    #expect(xml.fallbackStyleID == "xml-css")
    #expect(xml.requiredNamespace == xmlNamespace)
    #expect(xml.requiredModules == ["graphics", "figures"])
    try book.replaceTitle(with: "Edited")
    let reopened = try EPUB(data: book.data(), linkValidation: .onOpen)
    #expect(reopened.resources == before)
    #expect(try reopened.fallbackChain(for: "drawing").map(\.id) == ["alternate", "main"])
    #expect(try reopened.resourceData(id: "xml-css") == book.resourceData(id: "xml-css"))
}

@Test func rejectsBrokenEPUB2FallbackChainsAndRetainsManifestInRecovery() throws {
    let valid = try fallbackBook()
    let original = try valid.data()
    let broken = try replacingEntry(in: original, path: "package.opf") {
        $0.replacingOccurrences(of: #"fallback="main""#, with: #"fallback="drawing""#)
            .replacingOccurrences(of: #"fallback-style="xml-css""#, with: #"fallback-style="main""#)
    }
    let recovered = try EPUB(data: broken, mode: .recovery)
    #expect(Set(recovered.diagnostics.map(\.code)) == [.fallbackCycle, .invalidFallback])
    #expect(recovered.resources.first { $0.id == "alternate" }?.fallbackStyleID == "main")
    #expect(throws: EPUB.Failure.self) { try recovered.fallbackChain(for: "drawing") }
    #expect(throws: EPUB.Failure.invalidBook(recovered.diagnostics)) { try EPUB(data: broken) }
    #expect(throws: EPUB.Failure.invalidBook(recovered.diagnostics)) { try recovered.data() }
}

#if os(macOS) || os(Linux)
    @Test(
        .enabled(if: ProcessInfo.processInfo.environment["SWIFT_EBOOK_EPUBCHECK"] != nil),
        arguments: [EPUB.Version.epub2, .epub3]
    )
    func epubPackageFeaturesPassEPUBCheckAfterTitleEdit(version: EPUB.Version) throws {
        var book = try version == .epub2 ? fallbackBook() : navigationBook()
        try book.replaceTitle(with: "Edited")
        let validatorPath = try #require(ProcessInfo.processInfo.environment["SWIFT_EBOOK_EPUBCHECK"])
        let folder = try epubTestDirectory()
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("package-features.epub")
        try book.write(to: file)
        let validator = Process()
        validator.executableURL = URL(fileURLWithPath: validatorPath)
        validator.arguments = [file.path]
        try validator.run()
        validator.waitUntilExit()
        #expect(validator.terminationStatus == 0)
    }
#endif

private let landmarks = EPUB.Landmarks(
    title: "Find & read",
    entries: [
        .init(label: "Start", href: "text-main.xhtml#start", roles: [.bodyMatter]),
        .init(label: "Illustrations", href: "text-main.xhtml#plates", roles: [.backMatter, .listOfIllustrations]),
    ],
    isHidden: true
)

private let collections: [EPUB.PackageCollection] = [
    .init(
        roles: ["https://example.org/roles#resources"],
        id: "resources",
        language: "en",
        direction: .ltr,
        metadata: .init(entries: [.dublinCore(.title, "Selected resources")], attributes: ["id": "group-metadata"]),
        children: [
            .init(
                roles: ["https://example.org/roles#plates"],
                links: [
                    .init(href: "text-main.xhtml#plates", mediaType: MediaType.xhtml, id: "plate-link")
                ]
            )
        ],
        links: [.init(href: "text-main.xhtml#start")]
    )
]

private func navigationBook(
    landmarks: EPUB.Landmarks = landmarks,
    packageCollections: [EPUB.PackageCollection] = collections
) throws -> EPUB {
    let chapter = EPUB.XHTMLContentDocument(
        id: "main",
        title: "Main",
        blocks: [
            .init(content: [.text("Start")], attributes: ["id": "start"]),
            .init(content: [.text("Illustrations")], attributes: ["id": "plates"]),
        ]
    )
    return try EPUB(
        version: .epub3,
        title: "Book",
        language: "en",
        contentDocuments: [chapter],
        landmarks: landmarks,
        packageCollections: packageCollections
    )
}

private let xmlNamespace = "https://example.org/drawing"

private func fallbackBook() throws -> EPUB {
    let css = EPUB.Asset(
        id: "xml-css",
        mediaType: .css,
        source: .file(path: "island.css", data: Data("drawing { display: block; }".utf8))
    )
    let xml = Data("<drawing xmlns=\"\(xmlNamespace)\">Drawing</drawing>".utf8)
    return try EPUB(
        version: .epub2,
        title: "Book",
        language: "en",
        contentDocuments: [.init(id: "main", title: "Main", blocks: [.init(content: [.text("Available as text.")])])],
        assets: [
            .init(
                id: "drawing",
                mediaType: .xml,
                source: .file(path: "drawing.xml", data: xml),
                fallbackID: "alternate",
                requiredNamespace: xmlNamespace
            ),
            .init(
                id: "alternate",
                mediaType: .xml,
                source: .file(path: "alternate.xml", data: xml),
                fallbackID: "main",
                fallbackStyleID: "xml-css",
                requiredNamespace: xmlNamespace,
                requiredModules: ["graphics", "figures"]
            ),
            css,
        ]
    )
}

private func replacingEntry(in data: Data, path: String, transform: (String) -> String) throws -> Data {
    let archive = try Archive(data: data, accessMode: .read)
    return try makeEPUBArchive(
        archive.map { entry in
            var bytes = Data()
            _ = try archive.extract(entry) { bytes.append($0) }
            if entry.path == path { bytes = Data(transform(String(decoding: bytes, as: UTF8.self)).utf8) }
            return (entry.path, bytes)
        }
    )
}
