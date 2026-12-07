import EBOOKCore
import EPUB
import Foundation
import Testing
import ZIPFoundation

private typealias Overlay = EPUB.MediaOverlay

@Test func createsReadsAndPreservesMediaOverlaysInEPUB3() throws {
    let model = sampleOverlay()
    let audio = try silentMP3()
    let created = try narrationBook(overlay: model, source: .file(path: "media/chapter audio.mp3", data: audio))
    let source = try created.data()
    let directory = try epubTestDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let url = directory.appendingPathComponent("narrated.epub")
    try source.write(to: url)

    var book = try EPUB(contentsOf: url, mediaOverlayValidation: .onOpen)
    let parsed = try book.mediaOverlay(for: "narrated")
    let overlay = try #require(parsed)
    #expect(overlay == model)
    #expect(overlay.segments.map(\.text.fragment) == ["heading", "café", "rest"])
    #expect(overlay.segments.map(\.audio?.clipBegin) == [nil, 0.125, nil])
    #expect(overlay.segments.map(\.audio?.clipEnd) == [0.125, 0.5, nil])
    #expect(
        book.mediaOverlayMetadata
            == .init(
                duration: 0.5,
                overlayDurations: ["text-sync": 0.5],
                narrators: ["Reader"],
                activeClass: "speaking",
                playbackActiveClass: "playing"
            )
    )
    #expect(try book.mediaOverlay(for: "unvoiced") == nil)
    #expect(book.mediaOverlayDiagnostics().isEmpty)
    #expect(try book.resourceData(id: "voice") == audio)

    try book.replaceTitle(with: "A new title")
    try book.write(to: url)
    let edited = try Data(contentsOf: url)
    let reopened = try EPUB(data: edited, mediaOverlayValidation: .onOpen)
    #expect(reopened.title == "A new title")
    #expect(reopened.mediaOverlayMetadata == book.mediaOverlayMetadata)
    #expect(try reopened.mediaOverlay(for: "narrated") == overlay)
    let before = try Archive(data: source, accessMode: .read)
    let after = try Archive(data: edited, accessMode: .read)
    for entry in before where entry.path != book.packagePath {
        #expect(try extract(entry.path, from: after) == extract(entry.path, from: before))
    }
}

@Test func readsSMILClockFormsAndPackageVocabularyAlias() throws {
    let original = try narrationBook().data()
    let source = try rewriteNarrationArchive(
        original,
        entries: [
            "sync/chapter.smil": {
                $0.replacingOccurrences(of: "0.125s", with: "125ms")
                    .replacingOccurrences(of: "0.5s", with: "00:00.5")
            },
            "package.opf": {
                $0.replacingOccurrences(
                    of: "unique-identifier=",
                    with:
                        #"prefix="mo: http://www.idpf.org/epub/vocab/overlays/#" unique-identifier="#
                )
                .replacingOccurrences(of: "property=\"media:", with: "property=\"mo:")
                .replacingOccurrences(of: ">0.5s</meta>", with: ">0:00:00.50</meta>")
            },
        ]
    )
    let book = try EPUB(data: source, mediaOverlayValidation: .onOpen)
    #expect(book.mediaOverlayMetadata.duration == 0.5)
    #expect(try book.mediaOverlay(for: "narrated") == sampleOverlay())
}

@Test func reportsBadOverlayClipsAndAnchorsAndRecoversAvailableSegments() throws {
    let original = try narrationBook().data()
    let source = try rewriteNarrationArchive(
        original,
        entries: [
            "sync/chapter.smil": {
                $0.replacingOccurrences(of: #"clipEnd="0.125s""#, with: #"clipEnd="0s""#)
                    .replacingOccurrences(of: "#caf%C3%A9", with: "#missing")
            }
        ]
    )
    let book = try EPUB(data: source)
    #expect(book.diagnostics.isEmpty)
    let issues = book.mediaOverlayDiagnostics()
    #expect(issues.map(\.code) == [.invalidMediaOverlayClock, .missingMediaOverlayAnchor])
    #expect(throws: EPUB.Failure.invalidBook(issues)) { try book.mediaOverlay(for: "narrated") }
    #expect(throws: EPUB.Failure.invalidBook(issues)) {
        try EPUB(data: source, mediaOverlayValidation: .onOpen)
    }
    let recovered = try EPUB(data: source, mode: .recovery, mediaOverlayValidation: .onOpen)
    #expect(try recovered.mediaOverlay(for: "narrated", mode: .recovery)?.segments.map(\.text.fragment) == ["rest"])
    #expect(throws: EPUB.Failure.invalidBook(issues)) { try recovered.data() }
}

@Test func validatesOverlayAssociationsAndRequiredPackageDurations() throws {
    let original = try narrationBook().data()
    let source = try rewriteNarrationArchive(
        original,
        entries: [
            "package.opf": {
                $0.replacingOccurrences(of: #"media-overlay="text-sync""#, with: #"media-overlay="not-a-smil""#)
                    .replacingOccurrences(
                        of: ##"<meta property="media:duration" refines="#text-sync">0.5s</meta>"##,
                        with: ""
                    )
            }
        ]
    )
    let book = try EPUB(data: source, mode: .recovery)
    #expect(book.diagnostics.map(\.code) == [.invalidMediaOverlayAssociation, .missingMediaOverlayDuration])
    #expect(throws: EPUB.Failure.invalidBook(book.diagnostics)) { try EPUB(data: source) }
    #expect(throws: EPUB.Failure.invalidBook(book.diagnostics)) { try book.data() }
}

@Test func requiresDurationForUnboundedLocalClipsAndKeepsRemoteAudioAsReference() throws {
    let audio = try silentMP3()
    let overlay = Overlay(
        id: "text-sync",
        path: "sync/chapter.smil",
        nodes: [
            .segment(.init(text: .init(resourceID: "narrated", fragment: "heading"), audio: .init(resourceID: "voice")))
        ]
    )
    let local: EPUB.Asset.Source = .file(path: "audio.mp3", data: audio)
    #expect(throws: EPUB.Failure.self) { try narrationBook(overlay: overlay, source: local) }
    let timed = try narrationBook(overlay: overlay, source: local, durations: ["text-sync": 0.576])
    #expect(timed.mediaOverlayMetadata.duration == 0.576)
    #expect(try timed.mediaOverlay(for: "narrated")?.segments.first?.audio?.clipEnd == nil)

    let url = "https://example.com/voice.mp3"
    let remote = try narrationBook(overlay: overlay, source: .remote(href: url))
    #expect(remote.mediaOverlayMetadata.duration == 0)
    #expect(remote.resources.first { $0.id == "voice" }?.location == .remote(href: url))
    #expect(remote.resources.first { $0.id == "text-sync" }?.properties == ["remote-resources"])
    #expect(try remote.mediaOverlay(for: "narrated") == overlay)
    #expect(throws: EPUB.Failure.remoteResource(url)) { try remote.resourceData(id: "voice") }
}

#if os(macOS) || os(Linux)
    @Test(.enabled(if: ProcessInfo.processInfo.environment["SWIFT_EBOOK_EPUBCHECK"] != nil))
    func mediaOverlayEPUBPassesEPUBCheckBeforeAndAfterEdit() throws {
        let executable = try #require(ProcessInfo.processInfo.environment["SWIFT_EBOOK_EPUBCHECK"])
        let directory = try epubTestDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let original = directory.appendingPathComponent("narrated.epub")
        let edited = directory.appendingPathComponent("edited.epub")
        try narrationBook().write(to: original)
        var book = try EPUB(contentsOf: original)
        try book.replaceTitle(with: "Edited narration title")
        try book.write(to: edited)

        for url in [original, edited] {
            let validator = Process()
            validator.executableURL = URL(fileURLWithPath: executable)
            validator.arguments = [url.path]
            try validator.run()
            validator.waitUntilExit()
            #expect(validator.terminationStatus == 0)
        }
    }
#endif

private func narrationBook(
    overlay: Overlay = sampleOverlay(),
    source: EPUB.Asset.Source? = nil,
    durations: [String: Double] = [:]
) throws -> EPUB {
    let audioSource = try source ?? .file(path: "media/text-audio.mp3", data: silentMP3())
    return try EPUB(
        version: .epub3,
        title: "Narrated book",
        language: "en",
        contentDocuments: [
            .init(
                id: "narrated",
                title: "Narrated",
                blocks: [
                    .init(.heading(level: 1), content: [.text("Narrated")], attributes: ["id": "heading"]),
                    .init(content: [.text("One paragraph.")], attributes: ["id": "café"]),
                    .init(content: [.text("Text for speech synthesis.")], attributes: ["id": "rest"]),
                ]
            ),
            .init(id: "unvoiced", title: "Unvoiced", blocks: [.init(content: [.text("An ordinary chapter.")])]),
        ],
        assets: [
            .init(id: "voice", mediaType: .mp3, source: audioSource),
            .init(
                id: "highlight",
                mediaType: .css,
                source: .file(
                    path: "highlight.css",
                    data: Data(".speaking { color: navy; } .playing { background: white; }".utf8)
                )
            ),
        ],
        stylesheets: ["highlight.css"],
        mediaOverlays: [overlay],
        mediaOverlayMetadata: .init(
            overlayDurations: durations,
            narrators: ["Reader"],
            activeClass: "speaking",
            playbackActiveClass: "playing"
        )
    )
}

private func sampleOverlay() -> Overlay {
    Overlay(
        id: "text-sync",
        path: "sync/chapter.smil",
        nodes: [
            .sequence(
                .init(
                    text: .init(resourceID: "narrated"),
                    nodes: [
                        .segment(
                            .init(
                                text: .init(resourceID: "narrated", fragment: "heading"),
                                audio: .init(resourceID: "voice", clipEnd: 0.125),
                                id: "heading-segment"
                            )
                        ),
                        .segment(
                            .init(
                                text: .init(resourceID: "narrated", fragment: "café"),
                                audio: .init(resourceID: "voice", clipBegin: 0.125, clipEnd: 0.5)
                            )
                        ),
                        .segment(.init(text: .init(resourceID: "narrated", fragment: "rest"))),
                    ],
                    id: "sequence",
                    types: ["chapter"]
                )
            )
        ]
    )
}

private func rewriteNarrationArchive(_ data: Data, entries: [String: (String) -> String]) throws -> Data {
    let archive = try Archive(data: data, accessMode: .read)
    return try makeEPUBArchive(
        archive.map { entry in
            let input = try extract(entry.path, from: archive)
            guard let replace = entries[entry.path] else { return (entry.path, input) }
            return (entry.path, Data(replace(String(decoding: input, as: UTF8.self)).utf8))
        }
    )
}

// A short, synthetic silent MP3 permits EPUBCheck to verify the actual packaged audio resource.
private func silentMP3() throws -> Data {
    try #require(
        Data(
            base64Encoded: """
                //sYxAADwAABpAAAACAAADSAAAAETEFNRTQuMFVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVV
                VVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVMQU1FNC4wVVVVVVVVVVVVVVVV//sYxD2D
                wAABpAAAACAAADSAAAAEVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVV
                VVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVMQU1FNC4wVVVVVVVVVVVVVVVV//sYxHsDwAABpAAA
                ACAAADSAAAAEVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVV
                VVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVMQU1FNC4wVVVVVVVVVVVVVVVV//sYxLiDwAABpAAAACAAADSA
                AAAEVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVV
                VVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVMQU1FNC4wVVVVVVVVVVVVVVVV//sYxMIDwAABpAAAACAAADSAAAAEVVVV
                VVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVV
                VVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVMQU1FNC4wVVVVVVVVVVVVVVVV//sYxMIDwAABpAAAACAAADSAAAAEVVVVVVVVVVVV
                VVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVV
                VVVVVVVVVVVVVVVVVVVVVVVVVVVMQU1FNC4wVVVVVVVVVVVVVVVV//sYxMIDwAABpAAAACAAADSAAAAEVVVVVVVVVVVVVVVVVVVV
                VVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVV
                VVVVVVVVVVVVVVVVVVVMQU1FNC4wVVVVVVVVVVVVVVVV//sYxMIDwAABpAAAACAAADSAAAAEVVVVVVVVVVVVVVVVVVVVVVVVVVVV
                VVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVV
                VVVVVVVVVVVMQU1FNC4wVVVVVVVVVVVVVVVV//sYxMIDwAABpAAAACAAADSAAAAEVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVV
                VVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVV
                VVVMQU1FNC4wVVVVVVVVVVVVVVVV//sYxMIDwAABpAAAACAAADSAAAAEVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVV
                VVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVMQU1F
                NC4wVVVVVVVVVVVVVVVV//sYxMIDwAABpAAAACAAADSAAAAEVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVV
                VVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVMQU1FNC4wVVVV
                VVVVVVVVVVVV//sYxMIDwAABpAAAACAAADSAAAAEVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVV
                VVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVMQU1FNC4wVVVVVVVVVVVV
                VVVV//sYxMIDwAABpAAAACAAADSAAAAEVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVV
                VVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVMQU1FNC4wVVVVVVVVVVVVVVVV//sY
                xMIDwAABpAAAACAAADSAAAAEVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVV
                VVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVV//sYxMIDwAAB
                pAAAACAAADSAAAAEVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVV
                VVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVV//sYxMIDwAABpAAAACAA
                ADSAAAAEVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVV
                VVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVV//sYxMIDwAABpAAAACAAADSAAAAE
                VVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVV
                VVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVV
                """,
            options: .ignoreUnknownCharacters
        )
    )
}
