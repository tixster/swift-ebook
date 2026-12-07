import Foundation
import Testing
import ZIPFoundation

func makeEPUBArchive(_ entries: [(String, Data)]) throws -> Data {
    let archive = try Archive(accessMode: .create)
    for (path, data) in entries {
        try archive.addEntry(with: path, type: .file, uncompressedSize: Int64(data.count)) { position, size in
            let start = Int(position)
            return data.subdata(in: start..<start + size)
        }
    }
    return try #require(archive.data)
}

func extract(_ path: String, from archive: Archive) throws -> Data {
    let entry = try #require(archive[path])
    var bytes = Data()
    _ = try archive.extract(entry) { bytes.append($0) }
    return bytes
}

func epubTestDirectory() throws -> URL {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
    return folder
}
