import EBOOKCore

#if canImport(FoundationEssentials)
    public import FoundationEssentials
    #if os(macOS) || os(Linux)
        import class Foundation.FileHandle
        import class Foundation.FileManager
        import class Foundation.Process
    #endif
#else
    public import Foundation
#endif

extension EBOOK {
    public enum MediaError: Error, Equatable {
        case invalidOptions
        case invalidImage
        case unsupportedImage
        case missingBackend
        case toolFailed(String, Int32)
        case invalidFont(String)
    }

    /// Supply a font engine on any platform. The output must retain the original container.
    public func subsettingFonts(
        additionalText: String = "",
        using subset: (Data, Set<Unicode.Scalar>) throws -> Data
    ) throws -> Self {
        var result = try resolvingResources()
        var characters = Set(additionalText.unicodeScalars)
        characters.formUnion(" 0123456789".unicodeScalars)
        for doc in result.documents {
            characters.formUnion(doc.root.text.unicodeScalars)
            for node in doc.root.descendants() {
                if let alt = node.attributes[.alt] { characters.formUnion(alt.unicodeScalars) }
            }
        }
        for i in result.resources.indices {
            let resource = result.resources[i]
            guard resource.mediaType.isFont, case let .file(path, bytes) = resource.source else { continue }
            guard let type = MediaType.detect(from: bytes), type.isFont else {
                throw MediaError.invalidFont(resource.id)
            }
            let output = try subset(bytes, characters)
            guard MediaType.detect(from: output) == type else { throw MediaError.invalidFont(resource.id) }
            result.resources[i].source = .file(path: path, data: output)
        }
        return result
    }
}

#if os(macOS) || os(Linux)
    extension EBOOK {
        /// Run a local FontTools pyftsubset executable without invoking a shell.
        public func subsettingFonts(using executable: URL, additionalText: String = "") throws -> Self {
            try subsettingFonts(additionalText: additionalText) { bytes, characters in
                try Self.mediaTool(executable, input: bytes) { input, output in
                    let list = input.appendingPathExtension("txt")
                    let scalars = characters.map(\.value).sorted().map { String($0, radix: 16) }.joined(separator: ",")
                    try Data(scalars.utf8).write(to: list)
                    return [
                        input.path, "--unicodes-file=" + list.path, "--output-file=" + output.path,
                        "--layout-features=*", "--ignore-missing-unicodes",
                    ]
                }
            }
        }

        static func mediaTool(
            _ executable: URL,
            input: Data,
            arguments: (URL, URL) throws -> [String]
        ) throws -> Data {
            let files = FileManager.default
            guard executable.isFileURL, files.isExecutableFile(atPath: executable.path) else {
                throw MediaError.missingBackend
            }
            let directory = files.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
            try files.createDirectory(
                at: directory,
                withIntermediateDirectories: false,
                attributes: [.posixPermissions: 0o700]
            )
            defer { try? files.removeItem(at: directory) }
            let source = directory.appendingPathComponent("input")
            let destination = directory.appendingPathComponent("output")
            try input.write(to: source)
            let tool = Process()
            tool.executableURL = executable
            tool.arguments = try arguments(source, destination)
            tool.standardInput = FileHandle.nullDevice
            tool.standardOutput = FileHandle.nullDevice
            try tool.run()
            tool.waitUntilExit()
            guard tool.terminationStatus == 0 else {
                throw MediaError.toolFailed(executable.lastPathComponent, tool.terminationStatus)
            }
            return try Data(contentsOf: destination)
        }
    }
#endif
