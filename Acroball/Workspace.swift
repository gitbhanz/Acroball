import AppKit
import Combine
import CryptoKit
import PDFKit
import UniformTypeIdentifiers

/// Keep the user-selected URL alive while PDFKit lazily reads pages.
final class DocumentAccess {
    let selectedURL: URL
    private let started: Bool
    init(_ url: URL) {
        self.selectedURL = url
        started = url.startAccessingSecurityScopedResource()
    }
    deinit { if started { selectedURL.stopAccessingSecurityScopedResource() } }
}

struct ReaderTab: Identifiable {
    let id: URL
    let document: PDFDocument
    let cover = CoverSlot()
    let access: DocumentAccess?
    var place: ReadingPlace
    var name: String { id.deletingPathExtension().lastPathComponent }
    // Reading preferences need a lookup key, not a stored list of filenames.
    static func preferenceKey(_ prefix: String, _ path: String) -> String {
        let digest = SHA256.hash(data: Data(path.utf8))
        return prefix + Data(digest).base64EncodedString()
    }

    static func positionKey(_ url: URL) -> String { preferenceKey("readingPlace:v2:", url.path) }
    static func displayKey(_ url: URL) -> String { preferenceKey("fileDisplay:v2:", url.path) }
}

@MainActor
final class Workspace: NSObject, ObservableObject, PDFViewDelegate {
    let canvas = ReadingView()
    let search = DocumentSearch()
    let recent: RecentHistory
    enum SidebarTab { case open, recent }
    @Published var sidebarTab = SidebarTab.open
    private let defaults: UserDefaults
    @Published private(set) var tabs: [ReaderTab] = []
    @Published private(set) var activeID: URL?
    @Published private(set) var pageNumber = 0
    @Published private(set) var zoomPercent = 100
    @Published private(set) var layout: PageLayout = .single
    @Published private(set) var isFitted = true
    @Published var showsSidebar = true
    @Published var showsThumbnails = false
    @Published var showsSearch = false
    @Published var showsSettings = false
    @Published var availableUpdate: String?
    var installUpdate: (() -> Void)?
    @Published private(set) var opening = false
    @Published var theme: ReaderAppearance { didSet { defaults.set(theme.rawValue, forKey: "appearance"); applyTheme() } }
    @Published private(set) var fileDisplay = FileDisplay()

    func adjust(_ value: FileDisplay) {
        guard let url = activeID, fileDisplay != value.bounded else { return }
        fileDisplay = value.bounded
        let key = ReaderTab.displayKey(url)
        if fileDisplay == FileDisplay() { defaults.removeObject(forKey: key) }
        else if let data = try? JSONEncoder().encode(fileDisplay) { defaults.set(data, forKey: key) }
        canvas.setColors(theme, fileDisplay)
    }
    @Published var remembersPlace: Bool {
        didSet {
            defaults.set(remembersPlace, forKey: "rememberPlace")
            if !remembersPlace {
                for key in defaults.dictionaryRepresentation().keys where key.hasPrefix("readingPlace:") {
                    defaults.removeObject(forKey: key)
                }
            }
        }
    }
    private var switching = false
    private struct OpenRequest {
        let url: URL
        let generation: UInt
        let recentID: URL?
        var restoring = false
        var place: ReadingPlace?
        var finalSelection: URL?
    }
    private var queue = [OpenRequest]()
    var active: ReaderTab? { tabs.first { $0.id == activeID } }
    var pageCount: Int { canvas.document?.pageCount ?? 0 }
    var titleChanged: ((String) -> Void)?

    init(defaults: UserDefaults = .standard, historyFile: URL? = nil) {
        recent = RecentHistory(file: historyFile ?? RecentHistory.defaultFile)
        Self.migrateFilePreferenceKeys(in: defaults)
        self.defaults = defaults
        theme = defaults.string(forKey: "appearance").flatMap(ReaderAppearance.init(rawValue:)) ?? .system
        remembersPlace = defaults.object(forKey: "rememberPlace") as? Bool ?? true
        super.init()
        canvas.delegate = self
        canvas.displayBox = .cropBox
        canvas.displayDirection = .vertical
        canvas.pageBreakMargins = NSEdgeInsets(top: 6, left: 5, bottom: 6, right: 5)
        canvas.minScaleFactor = 0.02
        canvas.maxScaleFactor = 12
        canvas.autoScales = false
        canvas.onMagnify = { [weak self] in self?.refresh() }
        NotificationCenter.default.addObserver(self, selector: #selector(pageChanged), name: .PDFViewPageChanged, object: canvas)
        NotificationCenter.default.addObserver(self, selector: #selector(scaleChanged), name: .PDFViewScaleChanged, object: canvas)
        applyTheme()
    }

    private static func migrateFilePreferenceKeys(in defaults: UserDefaults) {
        guard !defaults.bool(forKey: "migratedFilePreferencesV2") else { return }
        for (key, value) in defaults.dictionaryRepresentation() {
            for prefix in ["readingPlace:", "fileDisplay:"] where key.hasPrefix(prefix + "/") {
                let path = String(key.dropFirst(prefix.count))
                defaults.set(value, forKey: ReaderTab.preferenceKey(prefix + "v2:", path))
                defaults.removeObject(forKey: key)
            }
        }
        defaults.set(true, forKey: "migratedFilePreferencesV2")
    }

    private func applyTheme() {
        NSApp.appearance = theme == .system ? nil : NSAppearance(named: theme == .dark ? .darkAqua : .aqua)
        canvas.setColors(theme, fileDisplay)
        let sepia = theme == .sepia
        canvas.backgroundColor = NSColor(name: nil) { appearance in
            if sepia { return NSColor(srgbRed: 0.83, green: 0.79, blue: 0.72, alpha: 1) }
            return appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
                ? NSColor(calibratedWhite: 0.105, alpha: 1) : NSColor(calibratedWhite: 0.925, alpha: 1)
        }
    }

    func chooseFiles() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.pdf]
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.prompt = "Open"
        panel.begin { [weak self] result in
            if result == .OK { self?.enqueue(panel.urls) }
        }
    }

    func enqueue(_ urls: [URL]) {
        enqueue(urls, replacing: nil)
    }

    func clearRecentHistory() {
        recent.clear()
        NSDocumentController.shared.clearRecentDocuments(nil)
    }

    func openRecent(_ id: URL) {
        recent.prune()
        guard let entry = recent.items.first(where: { $0.id == id }) else { return }
        if let tab = tabs.first(where: { $0.id == id }) {
            select(id)
            sidebarTab = .open
            recent.record(tab.access?.selectedURL ?? id, id: id, replacing: nil)
        } else if let url = entry.resolve() {
            enqueue([url], replacing: id)
        } else {
            locateRecent(id)
        }
    }

    private func locateRecent(_ id: URL) {
        let generation = recent.generation
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.pdf]
        panel.message = "Choose the PDF to reopen “" + id.lastPathComponent + "”."
        panel.prompt = "Open"
        panel.begin { [weak self] response in
            guard let self, self.recent.generation == generation, response == .OK, let url = panel.url else { return }
            self.enqueue([url], replacing: id)
        }
    }

    private func enqueue(_ urls: [URL], replacing recentID: URL?) {
        queue += urls.filter(\.isFileURL).map { OpenRequest(url: $0, generation: recent.generation, recentID: recentID) }
        startOpening()
    }

    func restore(_ session: UpdateSession) {
        var requests = [OpenRequest]()
        var selected: URL?
        for file in session.files {
            var stale = false
            guard let url = try? URL(resolvingBookmarkData: file.bookmark, options: [.withSecurityScope, .withoutUI, .withoutMounting],
                                     relativeTo: nil, bookmarkDataIsStale: &stale), url.isFileURL else { continue }
            if file.selected { selected = url.standardizedFileURL.resolvingSymlinksInPath() }
            requests.append(OpenRequest(url: url, generation: recent.generation, recentID: nil, restoring: true,
                                        place: remembersPlace ? file.place : nil))
        }
        guard !requests.isEmpty else { return }
        requests[requests.count - 1].finalSelection = selected
        queue.insert(contentsOf: requests, at: 0)
        startOpening()
    }

    private func startOpening() {
        guard !opening, !queue.isEmpty else { return }
        opening = true
        Task {
            while !queue.isEmpty {
                let request = queue.removeFirst()
                await open(request)
                if let id = request.finalSelection, tabs.contains(where: { $0.id == id }) { select(id) }
            }
            opening = false
        }
    }

    private func open(_ request: OpenRequest) async {
        let input = request.url
        let access = DocumentAccess(input)
        let url = input.standardizedFileURL.resolvingSymlinksInPath()
        if tabs.contains(where: { $0.id == url }) {
            select(url)
        } else {
            let doc = await Task.detached(priority: .userInitiated) { PDFDocument(url: url) }.value
            guard let doc else {
                if request.restoring { return }
                if let id = request.recentID {
                    if request.generation == recent.generation { locateRecent(id) }
                } else { reportUnreadable(url) }
                return
            }
            if doc.isLocked && !unlock(doc, name: url.lastPathComponent) { return }
            guard doc.pageCount > 0 else { if !request.restoring { reportUnreadable(url) }; return }
            add(doc, at: url, access: access, initialPlace: request.place)
        }
        sidebarTab = .open
        // Clearing history also invalidates opens that were already waiting on disk I/O.
        if !request.restoring && request.generation == recent.generation { recent.record(input, id: url, replacing: request.recentID) }
    }

    nonisolated static func isAllowedExternalLink(_ url: URL) -> Bool {
        switch url.scheme?.lowercased() {
        case "https", "http": return url.host?.isEmpty == false
        case "mailto": return !url.path.isEmpty
        default: return false
        }
    }

    nonisolated func pdfViewWillClick(onLink sender: PDFView, with url: URL) {
        guard Self.isAllowedExternalLink(url) else { return }
        Task { @MainActor in NSWorkspace.shared.open(url) }
    }

    private func unlock(_ document: PDFDocument, name: String) -> Bool {
        let alert = NSAlert()
        alert.messageText = "Unlock \(name)"
        alert.informativeText = "Enter the document password."
        let field = NSSecureTextField(frame: NSRect(x: 0, y: 0, width: 250, height: 24))
        field.placeholderString = "Password"
        alert.accessoryView = field
        alert.addButton(withTitle: "Unlock")
        alert.addButton(withTitle: "Cancel")
        alert.window.initialFirstResponder = field
        while alert.runModal() == .alertFirstButtonReturn {
            if document.unlock(withPassword: field.stringValue) { return true }
            alert.informativeText = "That password didn’t unlock this PDF. Try again."
            field.selectText(nil)
        }
        return false
    }

    private func reportUnreadable(_ url: URL) {
        let alert = NSAlert()
        alert.messageText = "Couldn’t open \(url.lastPathComponent)"
        alert.informativeText = "Check that the file is available and contains a readable PDF."
        alert.runModal()
    }

    func add(_ document: PDFDocument, at url: URL, access: DocumentAccess? = nil, initialPlace: ReadingPlace? = nil) {
        if !tabs.contains(where: { $0.id == url }) {
            let place = (remembersPlace ? defaults.data(forKey: ReaderTab.positionKey(url)) : nil).flatMap {
                try? JSONDecoder().decode(ReadingPlace.self, from: $0)
            }
            tabs.append(ReaderTab(id: url, document: document, access: access, place: initialPlace ?? place ?? ReadingPlace()))
        }
        select(url)
    }

    func savePlace() {
        guard let i = tabs.firstIndex(where: { $0.id == activeID }), let place = canvas.place() else { return }
        let key = ReaderTab.positionKey(tabs[i].id)
        if tabs[i].place == place && (!remembersPlace || defaults.object(forKey: key) != nil) { return }
        tabs[i].place = place
        if remembersPlace, let data = try? JSONEncoder().encode(place) {
            defaults.set(data, forKey: key)
        }
    }

    func select(_ id: URL?) {
        guard activeID != id else { return }
        savePlace()
        switching = true
        let tab = tabs.first { $0.id == id }
        activeID = tab?.id
        fileDisplay = tab.flatMap { defaults.data(forKey: ReaderTab.displayKey($0.id)) }
            .flatMap { try? JSONDecoder().decode(FileDisplay.self, from: $0) }?.bounded ?? FileDisplay()
        canvas.setColors(theme, fileDisplay, replacingDocument: true)
        canvas.document = tab?.document
        search.bind(canvas)
        if let tab { canvas.restore(tab.place) }
        switching = false
        refresh()
        titleChanged?(tab?.id.lastPathComponent ?? "Acroball")
    }

    func close(_ id: URL) {
        guard let i = tabs.firstIndex(where: { $0.id == id }) else { return }
        if id == activeID {
            let neighbor = tabs.indices.contains(i + 1) ? tabs[i + 1].id : (i > 0 ? tabs[i - 1].id : nil)
            select(neighbor)
        }
        tabs.remove(at: i)
        canvas.colors.discardProfiles()
        if tabs.isEmpty { showsThumbnails = false; showsSearch = false }
    }

    func cycle(by step: Int) {
        guard let i = tabs.firstIndex(where: { $0.id == activeID }) else { return }
        select(tabs[(i + step + tabs.count) % tabs.count].id)
    }

    func fit(_ mode: PageLayout) {
        guard let page = canvas.currentPage else { return }
        switching = true
        canvas.apply(layout: mode, zoom: nil, page: page)
        canvas.go(to: page)
        switching = false
        refresh()
    }

    func zoom(by multiplier: CGFloat) {
        guard pageCount > 0 else { return }
        canvas.fitted = false
        canvas.scaleFactor = min(canvas.maxScaleFactor, max(canvas.minScaleFactor, canvas.scaleFactor * multiplier))
        refresh()
    }

    func go(to page: Int) {
        guard page >= 1, page <= pageCount, let target = canvas.document?.page(at: page - 1) else { return }
        canvas.fitPage(target)
        canvas.go(to: target)
    }

    func showFind() {
        guard activeID != nil else { return }
        showsSidebar = true
        sidebarTab = .open
        showsSearch = true
        NotificationCenter.default.post(name: .focusReaderSearch, object: nil)
    }

    @objc private func pageChanged() {
        guard !switching, !canvas.refreshingColors else { return }
        canvas.fitPage()
        refresh()
    }

    @objc private func scaleChanged() {
        if !switching && !canvas.refreshingColors { refresh() }
    }

    private func refresh() {
        let index = canvas.currentPage.flatMap { canvas.document?.index(for: $0) }
        let number = index.flatMap { $0 == NSNotFound ? nil : $0 + 1 } ?? 0
        if pageNumber != number { pageNumber = number }
        let percentage = Int((canvas.scaleFactor * 100).rounded())
        if zoomPercent != percentage { zoomPercent = percentage }
        let mode: PageLayout = canvas.displayMode == .twoUpContinuous ? .spread : .single
        if layout != mode { layout = mode }
        if isFitted != canvas.fitted { isFitted = canvas.fitted }
    }
}

extension Notification.Name {
    static let focusReaderSearch = Notification.Name("Acroball.focusSearch")
}
