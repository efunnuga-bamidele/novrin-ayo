import Foundation

/// All games, each in a file of its own with one older copy beside it.
public final class GameStore: @unchecked Sendable {
    public static let version = 1
    private struct Head: Decodable { let version: Int }
    private struct Whole: Codable { let version: Int, game: Game }
    public let folder: URL
    private let lock = NSLock()
    /// Files that must not be written: they are of a newer version or could not be read.
    private var closed: Set<String> = []
    public init(folder: URL) { self.folder = folder }

    public func file(_ id: String) -> URL { folder.appendingPathComponent("\(id).json") }
    /// Names with a space are never games, so the list does not see it.
    public func copy(_ id: String) -> URL { folder.appendingPathComponent("\(id) older.json") }
    /// The numbers of all games there. Throws when the folder is there but cannot be read.
    public func list() throws -> [String] {
        let names: [String]
        do { names = try FileManager.default.contentsOfDirectory(atPath: folder.path) } catch CocoaError.fileReadNoSuchFile { return [] }
        var ids = Set(names.filter { $0.hasSuffix(".json") }.map { String($0.dropLast(5)) }.filter(Game.isID))
        // A game of which only the copy is left
        for n in names where n.hasSuffix(" older.json") { let id = String(n.dropLast(11)); if Game.isID(id) { ids.insert(id) } }
        return ids.sorted()
    }
    public func load(_ id: String) -> (game: Game?, trouble: Trouble?) {
        let url = file(id)
        func close(_ t: Trouble) -> (Game?, Trouble?) { lock.withLock { _ = closed.insert(id) }; return (nil, t) }
        let data: Data
        do {
            if let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size > 16 << 20 { return close(.unreadable("It is too large.")) }
            data = try Data(contentsOf: url)
        } catch CocoaError.fileReadNoSuchFile { return old(id).map { ($0, .older(copy(id).lastPathComponent)) } ?? (nil, nil) } catch { return close(.unreadable(error.localizedDescription)) }
        if let head = try? JSONDecoder().decode(Head.self, from: data), head.version > Self.version { return close(.newer) }
        if let g = read(data, id) { return (g, nil) }
        for n in 1...999 {
            let kept = "\(id) damaged \(n).json"
            if renamex_np(url.path, folder.appendingPathComponent(kept).path, UInt32(RENAME_EXCL)) == 0 {
                let g = old(id)
                return (g, .damaged(kept: kept, older: g == nil ? nil : copy(id).lastPathComponent))
            }
            if errno != EEXIST { break }
        }
        return close(.unreadable("It is damaged and cannot be renamed."))
    }
    private func read(_ d: Data, _ id: String) -> Game? {
        guard let w = try? JSONDecoder().decode(Whole.self, from: d), w.version == Self.version else { return nil }
        var g = w.game
        // The name of the file counts, so a copy made in Finder does not take the place of another game
        if g.id != id { g.renew(id: id) }
        return g
    }
    private func old(_ id: String) -> Game? {
        let u = copy(id)
        guard let size = try? u.resourceValues(forKeys: [.fileSizeKey]).fileSize, size <= 16 << 20 else { return nil }
        return (try? Data(contentsOf: u)).flatMap { read($0, id) }
    }
    /// Writes beside the file, brings it to the disk, then swaps. At most every five minutes the file as it was becomes the copy.
    public func save(_ g: Game, isFlushed: Bool = true) throws {
        if lock.withLock({ closed.contains(g.id) }) { throw CocoaError(.fileWriteNoPermission) }
        let e = JSONEncoder()
        e.outputFormatting = [.sortedKeys]
        let data = try e.encode(Whole(version: Self.version, game: g)), url = file(g.id)
        try Self.write(data, to: url, isFlushed: isFlushed) {
            let d = (try? FileManager.default.attributesOfItem(atPath: self.copy(g.id).path))?[.modificationDate] as? Date
            if d.map({ abs($0.timeIntervalSinceNow) < 300 }) == true { return }
            // A second name for the old file; the swap then leaves it only this one
            let new = self.folder.appendingPathComponent(".\(g.id).copy").path
            unlink(new)
            if link(url.path, new) == 0 { _ = rename(new, self.copy(g.id).path); try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: self.copy(g.id).path) }
        }
    }
    public static func write(_ data: Data, to url: URL, isFlushed: Bool = true, before: () -> Void = {}) throws {
        let folder = url.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let new = folder.appendingPathComponent(".\(url.lastPathComponent).new")
        func error() -> NSError { NSError(domain: NSPOSIXErrorDomain, code: Int(errno)) }
        let f = open(new.path, O_WRONLY | O_CREAT | O_TRUNC | O_NOFOLLOW, 0o600)
        guard f >= 0 else { throw error() }
        do {
            let h = FileHandle(fileDescriptor: f, closeOnDealloc: false)
            defer { close(f) }
            try h.write(contentsOf: data)
            if isFlushed { guard fsync(f) == 0 else { throw error() } }
        } catch { unlink(new.path); throw error }
        before()
        guard rename(new.path, url.path) == 0 else { throw error() }
    }
    /// Takes the game away. `trash` moves one file.
    public func delete(_ id: String, trash: (URL) throws -> Void) throws {
        let m = FileManager.default
        // The copy first: otherwise the game would come back from it. When it is all there is, it goes where a game goes
        guard m.fileExists(atPath: file(id).path) else { if m.fileExists(atPath: copy(id).path) { try trash(copy(id)) }; return }
        if m.fileExists(atPath: copy(id).path) { try m.removeItem(at: copy(id)) }
        try trash(file(id))
    }
}
