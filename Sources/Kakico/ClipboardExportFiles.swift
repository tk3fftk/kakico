import Foundation

/// Keep published URLs stable while a receiver opens the file asynchronously.
actor ClipboardExportFiles {
    static let shared = ClipboardExportFiles(
        root: FileManager.default.temporaryDirectory.appendingPathComponent("Kakico-ClipboardExports"))

    private struct Entry {
        let url: URL
        let date: Date
        let size: Int

        // Directory enumeration may resolve /var to /private/var.
        func matches(_ current: URL?) -> Bool {
            url.deletingLastPathComponent().lastPathComponent == current?.deletingLastPathComponent().lastPathComponent
        }
    }

    private let root: URL
    private let capacity: Int
    private let fileLimit: Int
    private var entries: [Entry] = []
    private var lastScan: Date?

    init(root: URL, capacity: Int = 100_000_000, fileLimit: Int = 20_000_000) {
        self.root = root
        self.capacity = capacity
        self.fileLimit = fileLimit
    }

    func write(_ data: Data, named name: String, protecting current: URL?, now: Date = Date()) -> URL? {
        guard data.count <= min(fileLimit, capacity), !Task.isCancelled else { return nil }
        clean(protecting: current, now: now)
        guard lastScan != nil else { return nil }
        // Use the in-memory index under pressure, without rescanning the directory.
        var used = entries.reduce(0) { $0 + $1.size }
        if used + data.count > capacity {
            entries.removeAll { entry in
                guard used + data.count > capacity, !entry.matches(current),
                      remove(entry) else { return false }
                used -= entry.size
                return true
            }
        }
        guard used + data.count <= capacity, !Task.isCancelled,
              let url = writeExportFile(data, named: name, in: root) else { return nil }
        entries.append(Entry(url: url, date: now, size: data.count))
        return url
    }

    func clean(protecting current: URL?, now: Date = Date()) {
        if let lastScan, now.timeIntervalSince(lastScan) < 900 { return }
        do {
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
            let directories = try FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)
            entries = try directories.compactMap(readEntry).sorted { $0.date < $1.date }
            lastScan = now
        } catch {
            lastScan = nil
            return
        }
        entries.removeAll { entry in
            now.timeIntervalSince(entry.date) >= 86_400 && !entry.matches(current) && remove(entry)
        }
    }

    private func readEntry(_ directory: URL) throws -> Entry? {
        guard UUID(uuidString: directory.lastPathComponent) != nil else { return nil }
        let flags = try directory.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
        guard flags.isDirectory == true, flags.isSymbolicLink != true else { return nil }
        let files = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
        guard files.count == 1, let url = files.first, url.pathExtension == "webp" else { return nil }
        let info = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .creationDateKey, .fileSizeKey])
        guard info.isRegularFile == true, info.isSymbolicLink != true,
              let date = info.creationDate, let size = info.fileSize else { return nil }
        return Entry(url: url, date: date, size: size)
    }

    private func remove(_ entry: Entry) -> Bool {
        do {
            try FileManager.default.removeItem(at: entry.url)
            rmdir(entry.url.deletingLastPathComponent().path)
            return true
        } catch {
            return false
        }
    }
}
