import CryptoKit
import Foundation

/// One protected local file per account and API environment. Do not use the shared
/// defaults or a common guest file for a journal.
struct LifeMapFile {
    let url: URL

    init(userID: Int, server: String, root: URL = URL.applicationSupportDirectory) {
        let digest = SHA256.hash(data: Data("\(server)|\(userID)".utf8))
        let name = digest.map { String(format: "%02x", $0) }.joined()
        url = root.appending(path: "LifeMaps", directoryHint: .isDirectory)
            .appending(path: name + ".json")
    }

    func read() throws -> LifeMapBook {
        do {
            let data = try Data(contentsOf: url)
            var book = try JSONDecoder().decode(LifeMapBook.self, from: data)
            try book.guide.validate()
            // Older builds could persist an empty field after its answer was committed.
            book.drafts = book.drafts.filter { !$0.value.isEmpty }
            return book
        } catch CocoaError.fileReadNoSuchFile {
            return LifeMapBook(guide: try LifeMapGuide.load())
        }
    }

    func write(_ book: LifeMapBook) throws {
        var folder = url.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try folder.setResourceValues(values)
        try JSONEncoder().encode(book).write(to: url, options: [.atomic, .completeFileProtection])
    }

    func erase() throws {
        do { try FileManager.default.removeItem(at: url) }
        catch CocoaError.fileNoSuchFile { return }
    }
}
