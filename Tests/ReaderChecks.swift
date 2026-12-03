import AppKit
import PDFKit
import CoreText

/// Compile with the reader sources (excluding the application entry point).
/// The only arguments are a project-local fixture directory.
@main
struct ReaderChecks {
    static func fixture(at url: URL, pages: Int, rotated: Bool = false) throws {
        var box = CGRect(x: 0, y: 0, width: 540, height: 720)
        let context = CGContext(url as CFURL, mediaBox: &box, nil)!
        for page in 1...pages {
            context.beginPDFPage(nil)
            let text = NSAttributedString(string: "Acroball reading check — page \(page)",
                                          attributes: [.font: NSFont.systemFont(ofSize: 22)])
            context.textPosition = CGPoint(x: 45, y: 640)
            CTLineDraw(CTLineCreateWithAttributedString(text), context)
            context.endPDFPage()
        }
        context.closePDF()
        if rotated {
            let doc = PDFDocument(url: url)!
            doc.page(at: 1)?.rotation = 90
            let data = doc.dataRepresentation()!
            try data.write(to: url, options: .atomic)
        }
    }

    struct Failure: Error, CustomStringConvertible { let description: String }
    static func check(_ test: Bool, _ name: String) throws {
        guard test else { throw Failure(description: name) }
        print("PASS", name)
    }

    @MainActor static func settle(_ seconds: Double = 0.12) async {
        try? await Task.sleep(nanoseconds: UInt64(seconds * 1e9))
    }

    @MainActor static func wait(_ predicate: () -> Bool) async throws {
        for _ in 0..<150 {
            if predicate() { return }
            await settle(0.04)
        }
        throw Failure(description: "Timed out waiting for PDFKit")
    }

    @MainActor static func main() async throws {
        setbuf(stdout, nil)
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.accessory)
        let root = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let first = root.appendingPathComponent("Reading check.pdf")
        let other = root.appendingPathComponent("Rotation check.pdf")
        try fixture(at: first, pages: 7)
        try fixture(at: other, pages: 3, rotated: true)
        let suite = "app.acroball.checks." + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let historyFile = root.appendingPathComponent(suite + ".plist")
        defer { try? FileManager.default.removeItem(at: historyFile) }
        let model = Workspace(defaults: defaults, historyFile: historyFile)
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 740, height: 600),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = model.canvas
        model.enqueue([first, other, first])
        try await wait { !model.opening }
        try check(model.tabs.count == 2 && model.activeID == first && model.pageCount == 7, "Open queue preserves order and selects an existing tab")
        let pdf = model.canvas
        model.fit(.single)
        await settle()
        let b = pdf.convert(pdf.currentPage!.bounds(for: .cropBox), from: pdf.currentPage!)
        try check(b.width <= pdf.bounds.width + 1 && b.height <= pdf.bounds.height + 1, "Entire single page fits")
        model.fit(.spread)
        await settle()
        let a = pdf.document!.page(at: 0)!, c = pdf.document!.page(at: 1)!
        let spread = pdf.convert(a.bounds(for: .cropBox), from: a).union(pdf.convert(c.bounds(for: .cropBox), from: c))
        try check(spread.width <= pdf.bounds.width + 1 && spread.height <= pdf.bounds.height + 1 && pdf.displayMode == .twoUpContinuous, "Adjacent pair fits together")
        model.fit(.single)
        model.go(to: 5)
        model.zoom(by: 1.6)
        await settle()
        let before = pdf.place()!
        try check(before.page == 4 && before.zoom != nil, "Manual zoom retains page five")
        model.select(other)
        model.fit(.single)
        model.go(to: 2)
        await settle()
        let rotated = pdf.document!.page(at: 1)!
        let rect = pdf.convert(rotated.bounds(for: .cropBox), from: rotated)
        try check(rotated.rotation == 90 && rect.width <= pdf.bounds.width + 1 && rect.height <= pdf.bounds.height + 1, "Rotated page fits")
        model.fit(.spread)
        model.go(to: 1)
        await settle()
        func assertMixedSpread() throws {
            let doc = pdf.document!
            let frames = (0...1).map { index in
                let page = doc.page(at: index)!
                return pdf.convert(page.bounds(for: .cropBox), from: page)
            }
            let pair = frames[0].union(frames[1])
            try check(pdf.bounds.insetBy(dx: -2, dy: -2).contains(pair), "Both pages of a mixed-rotation spread are fully visible: \(pair), viewport \(pdf.bounds)")
        }
        try assertMixedSpread()
        window.setContentSize(NSSize(width: 600, height: 540))
        await settle()
        try assertMixedSpread()
        model.go(to: 3)
        await settle()
        try check(pdf.visiblePages.contains(where: { pdf.document!.index(for: $0) == 2 }), "Unpaired final page remains reachable")
        model.select(first)
        await settle()
        let back = pdf.place()!
        try check(back.page == before.page && abs((back.zoom ?? 0) - (before.zoom ?? 0)) < 0.002, "Tab switch restores page and zoom")
        if let p = before.point, let q = back.point {
            try check(abs(p.y - q.y) < 3, "Tab switch restores vertical position within three PDF points")
        }
        model.search.query = "absent word"
        try await wait { model.search.status == "No matches" }
        model.search.query = "acroball"
        try await wait { model.search.count == 7 }
        model.search.move(by: -1)
        try check(model.search.status == "7 of 7", "Text search wraps backward across seven pages")
        model.search.query = "missing"
        model.search.query = "reading"
        try await wait { model.search.count == 7 }
        model.search.query = ""
        model.go(to: 4)
        await settle()
        let saved = pdf.place()!
        model.close(first)
        model.enqueue([first])
        try await wait { !model.opening }
        await settle()
        try check(pdf.place()?.page == saved.page, "Reopening the file restores its persisted page")
        model.remembersPlace = false
        model.close(first)
        model.enqueue([first])
        try await wait { !model.opening }
        try check(pdf.place()?.page == 0 && defaults.object(forKey: ReaderTab.positionKey(first)) == nil, "Turning off reading history clears saved positions")
        model.close(other)
        model.close(first)
        try check(model.activeID == nil && pdf.document == nil && model.tabs.isEmpty, "Closing the final tab releases the document")
        let book = root.appendingPathComponent("Long reading check.pdf")
        try fixture(at: book, pages: 250)
        model.enqueue([book, other])
        try await wait { !model.opening }
        var times = [Double]()
        for _ in 0..<24 {
            let start = ProcessInfo.processInfo.systemUptime
            model.cycle(by: 1)
            times.append((ProcessInfo.processInfo.systemUptime - start) * 1000)
            await settle(0.025)
        }
        model.select(book)
        model.search.query = "reading"
        try await wait { model.search.count == 250 }
        try check(model.pageCount == 250, "Search finds all 250 pages after repeated document switches")
        times.sort()
        print(String(format: "Warm document selection: median %.1f ms, p95 %.1f ms (24 switches, excludes display time).", times[12], times[22]))
        try await colorChecks(in: root, model: model, window: window)
        try await linkChecks(in: root, model: model, window: window)
        try await recentChecks(in: root, first: first, other: other)
        try await coverChecks(in: root, model: model)
        withExtendedLifetime(window) {}
    }
}
