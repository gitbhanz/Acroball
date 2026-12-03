import AppKit
import Combine

struct RecentFile: Codable, Identifiable {
    let url: URL
    let opened: Date
    fileprivate let bookmark: Data?
    var id: URL { url }

    func resolve() -> URL? {
        guard let bookmark else { return url }
        var stale = false
        // A successful reopen records a fresh bookmark, including after moves.
        return try? URL(resolvingBookmarkData: bookmark, options: [.withSecurityScope, .withoutUI, .withoutMounting],
                        relativeTo: nil, bookmarkDataIsStale: &stale)
    }
}

@MainActor
final class RecentHistory: ObservableObject {
    static let lifetime: TimeInterval = 30 * 24 * 60 * 60
    static var defaultFile: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Acroball/Recent.plist")
    }

    @Published private(set) var items = [RecentFile]()
    @Published private(set) var storageIssue: String?
    private(set) var generation: UInt = 0
    private let file: URL
    private var expiry: Timer?

    init(file: URL) {
        self.file = file
        do {
            let data = try Data(contentsOf: file)
            let records = try PropertyListDecoder().decode([RecentFile].self, from: data)
            var seen = Set<URL>()
            items = records.sorted { $0.opened > $1.opened }.filter {
                $0.url.isFileURL && seen.insert($0.id).inserted
            }
            prune()
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            // The history file is created on the first successful open.
        } catch { storageIssue = "Couldn’t read recent history." }
    }

    deinit { expiry?.invalidate() }

    func record(_ selectedURL: URL, id: URL, replacing oldID: URL?, at now: Date = Date()) {
        let bookmark = try? selectedURL.bookmarkData(options: [.withSecurityScope, .securityScopeAllowOnlyReadAccess],
                                                      includingResourceValuesForKeys: nil, relativeTo: nil)
        // A temporary bookmark-service failure needn't discard an existing read grant.
        let savedBookmark = bookmark ?? items.first(where: { $0.id == id })?.bookmark
        let entry = RecentFile(url: id, opened: now, bookmark: savedBookmark)
        items = [entry] + items.filter {
            $0.id != id && $0.id != oldID && $0.opened > now.addingTimeInterval(-Self.lifetime)
        }
        save()
        scheduleExpiry()
    }

    func prune(at now: Date = Date()) {
        let cutoff = now.addingTimeInterval(-Self.lifetime)
        let retained = items.filter { $0.opened > cutoff }
        if retained.count != items.count { items = retained; save() }
        scheduleExpiry()
    }

    func clear() {
        generation &+= 1
        expiry?.invalidate()
        expiry = nil
        items = []
        save()
    }

    private func save() {
        do {
            if items.isEmpty {
                do { try FileManager.default.removeItem(at: file) }
                catch let error as CocoaError where error.code == .fileNoSuchFile { }
            } else {
                let dir = file.deletingLastPathComponent()
                try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
                let encoder = PropertyListEncoder()
                encoder.outputFormat = .binary
                try encoder.encode(items).write(to: file, options: .atomic)
            }
            storageIssue = nil
        } catch { storageIssue = items.isEmpty ? "Couldn’t erase saved history. Try clearing it again." : "Couldn’t save recent history." }
    }

    private func scheduleExpiry() {
        expiry?.invalidate()
        expiry = nil
        guard let oldest = items.last else { return }
        let timer = Timer(fire: oldest.opened.addingTimeInterval(Self.lifetime), interval: 0, repeats: false) { [weak self] _ in
            Task { @MainActor in self?.prune() }
        }
        RunLoop.main.add(timer, forMode: .common)
        expiry = timer
    }
}
