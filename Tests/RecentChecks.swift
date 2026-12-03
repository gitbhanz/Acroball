import AppKit
import PDFKit

extension ReaderChecks {
    @MainActor static func recentChecks(in root: URL, first: URL, other: URL) async throws {
        let suite = "app.acroball.recent-checks." + UUID().uuidString
        let disk = root.appendingPathComponent(suite + ".plist")
        let defaults = UserDefaults(suiteName: suite)!
        defer {
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: disk)
        }

        let place = try JSONEncoder().encode(ReadingPlace(page: 2))
        defaults.set(place, forKey: "readingPlace:" + first.path)
        let display = try JSONEncoder().encode(FileDisplay(brightness: -12))
        defaults.set(display, forKey: "fileDisplay:" + first.path)
        let model = Workspace(defaults: defaults, historyFile: disk)
        try check(defaults.data(forKey: ReaderTab.positionKey(first)) == place &&
                  defaults.data(forKey: ReaderTab.displayKey(first)) == display &&
                  defaults.dictionaryRepresentation().keys.allSatisfy { !$0.contains(first.path) },
                  "Existing file preferences survive migration without retaining a filename history")

        model.enqueue([first, other, first])
        try await wait { !model.opening }
        try check(model.recent.items.map(\.id) == [first, other], "Successful opens are newest first and reopening an existing tab does not duplicate it")
        model.close(first)
        model.close(other)
        let restarted = Workspace(defaults: defaults, historyFile: disk)
        try check(restarted.recent.items.map(\.id) == [first,other], "Recent files survive a fresh workspace")
        restarted.sidebarTab = .recent
        restarted.openRecent(other)
        try await wait { !restarted.opening }
        try check(restarted.activeID == other && restarted.sidebarTab == .open && restarted.recent.items.first?.id == other,
                  "Reopening a saved recent PDF selects it, promotes it, and returns to Open")

        restarted.clearRecentHistory()
        try check(restarted.recent.items.isEmpty && !FileManager.default.fileExists(atPath: disk.path) &&
                  restarted.activeID == other && FileManager.default.fileExists(atPath: other.path),
                  "Clear erases the live list and stored file with its bookmarks while preserving the open PDF")
        restarted.savePlace()
        restarted.close(other)
        try check(RecentHistory(file: disk).items.isEmpty, "Saving position and closing a tab cannot resurrect cleared history")
        restarted.enqueue([first, other])
        try await wait { !restarted.opening }
        restarted.remembersPlace = true
        let updateWindow = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 680, height: 490),
                                    styleMask: [.borderless], backing: .buffered, defer: false)
        updateWindow.contentView = restarted.canvas
        await settle()
        restarted.fit(.single)
        // A middle page avoids PDFKit clamping the last page against the viewport bottom.
        restarted.go(to: 2)
        await settle()
        try check(restarted.canvas.place()?.page == 1, "Update handoff starts on the rotated document's middle page")
        restarted.select(first)
        restarted.go(to: 4)
        await settle()
        restarted.clearRecentHistory()
        let snapshot = root.appendingPathComponent(suite + "-update.plist")
        defer { try? FileManager.default.removeItem(at: snapshot) }
        try UpdateSession.save(restarted, to: snapshot, build: "11")
        guard let update = UpdateSession.take(from: snapshot, build: "12") else { throw Failure(description: "Missing restart snapshot") }
        try check(!FileManager.default.fileExists(atPath: snapshot.path), "A new build consumes its restart snapshot once")
        let restored = Workspace(defaults: defaults, historyFile: disk)
        updateWindow.contentView = restored.canvas
        restored.restore(update)
        try await wait { !restored.opening }
        try check(restored.tabs.map(\.id) == [first, other] && restored.activeID == first &&
                  restored.tabs.map(\.place.page) == [3, 1] && restored.recent.items.isEmpty,
                  "Update restoration keeps tab order, selection and reading positions while honoring cleared history (pages: \(restored.tabs.map(\.place.page)), selection: \(restored.activeID == first), recents: \(restored.recent.items.count), order: \(restored.tabs.map(\.id) == [first, other]))")
        restarted.remembersPlace = false
        try UpdateSession.save(restarted, to: snapshot, build: "12")
        let privateSession = UpdateSession.take(from: snapshot, build: "13")
        try check(privateSession?.files.count == 2 && privateSession?.files.allSatisfy { $0.place == nil } == true,
                  "Disabling reading position excludes all positions from the update handoff")
        try UpdateSession.save(restarted, to: snapshot, build: "13")
        try check(UpdateSession.take(from: snapshot, build: "13") == nil && !FileManager.default.fileExists(atPath: snapshot.path),
                  "An abandoned update discards its one-time bookmarks")
        restarted.close(first)
        restarted.close(other)
        restarted.enqueue([first, other])
        restarted.clearRecentHistory()
        try await wait { !restarted.opening }
        try check(restarted.recent.items.isEmpty && !FileManager.default.fileExists(atPath: disk.path),
                  "Clearing during a queued open prevents older requests from repopulating history")
        restarted.enqueue([first])
        try await wait { !restarted.opening }
        try check(restarted.recent.items.map(\.id) == [first], "An explicit open after clearing starts a new history")

        let now = Date(), cutoff = now.addingTimeInterval(-RecentHistory.lifetime)
        let history = restarted.recent
        history.clear()
        history.record(first, id: first, replacing: nil, at: cutoff)
        history.record(other, id: other, replacing: nil, at: cutoff.addingTimeInterval(60))
        history.prune(at: now)
        try check(history.items.map(\.id) == [other] && RecentHistory(file: disk).items.map(\.id) == [other],
                  "Thirty-day cutoff removes expired entries from memory and storage")
        history.prune(at: now.addingTimeInterval(60))
        try check(history.items.isEmpty && !FileManager.default.fileExists(atPath: disk.path),
                  "Expiration of the last entry also deletes the backing file")
        history.clear()
        try check(history.storageIssue == nil, "Repeated clears on empty history succeed")
    }
}
