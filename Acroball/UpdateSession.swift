import Foundation

struct UpdateSession: Codable {
    struct File: Codable {
        let bookmark: Data
        let selected: Bool
        let place: ReadingPlace?
    }
    let build: String
    let saved: Date
    let files: [File]

    @MainActor static var location: URL {
        RecentHistory.defaultFile.deletingLastPathComponent().appendingPathComponent("UpdateSession.plist")
    }

    @MainActor static func save(_ workspace: Workspace, to url: URL, build: String) throws {
        workspace.savePlace()
        let files = try workspace.tabs.map { tab in
            let bookmark = try (tab.access?.selectedURL ?? tab.id).bookmarkData(
                options: [.withSecurityScope, .securityScopeAllowOnlyReadAccess],
                includingResourceValuesForKeys: nil, relativeTo: nil)
            return File(bookmark: bookmark, selected: tab.id == workspace.activeID,
                        place: workspace.remembersPlace ? tab.place : nil)
        }
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try encoder.encode(Self(build: build, saved: Date(), files: files)).write(to: url, options: .atomic)
    }

    static func take(from url: URL, build: String) -> Self? {
        guard let data = try? Data(contentsOf: url),
              (try? FileManager.default.removeItem(at: url)) != nil,
              let session = try? PropertyListDecoder().decode(Self.self, from: data),
              build.compare(session.build, options: .numeric) == .orderedDescending,
              Date().timeIntervalSince(session.saved) < 86400 else { return nil }
        return session
    }
}
