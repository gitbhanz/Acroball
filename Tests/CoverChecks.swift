import AppKit
import PDFKit
import SwiftUI

extension ReaderChecks {
    @MainActor static func coverChecks(in root: URL, model: Workspace) async throws {
        let cover = root.appendingPathComponent("Orbit.pdf")
        let blank = root.appendingPathComponent("Blank cover.pdf")
        func fixture(_ url: URL, illustrated: Bool) {
            var box = CGRect(x: 0, y: 0, width: 320, height: 400)
            let pdf = CGContext(url as CFURL, mediaBox: &box, nil)!
            for first in [true, false] {
                pdf.beginPDFPage(nil)
                if !first || illustrated {
                    pdf.setFillColor(red: 0.84, green: 0.16, blue: 0.07, alpha: 1)
                    pdf.fill(box)
                    pdf.setFillColor(gray: 0.95, alpha: 1)
                    pdf.fillEllipse(in: CGRect(x: 60, y: 100, width: 220, height: 220))
                    pdf.setFillColor(gray: 0.1, alpha: 1)
                    pdf.fillEllipse(in: CGRect(x: 100, y: 168, width: 120, height: 120))
                }
                pdf.endPDFPage()
            }
            pdf.closePDF()
        }
        fixture(cover, illustrated: true)
        fixture(blank, illustrated: false)
        for tab in model.tabs { model.close(tab.id) }
        model.clearRecentHistory()
        model.theme = .light
        model.enqueue([cover, blank])
        try await wait { !model.opening }
        let orbit = model.tabs[0], empty = model.tabs[1]
        let loader = CoverLoader.shared
        let image = await loader.image(for: .tab(orbit))
        try check(image?.width == 64 && image?.height == 80, "Book covers fit a 64 × 80 pixel budget")
        try check(await loader.image(for: .tab(orbit)) === image, "Both open-tab layouts reuse the same rendered cover")
        try check(await loader.image(for: .tab(empty)) == nil, "A blank first page uses the document icon even when page two has artwork")
        let rotated = PDFDocument(url: cover)!
        rotated.page(at: 0)!.rotation = 90
        let landscape = ReaderTab(id: cover, document: rotated, access: nil, place: ReadingPlace())
        let side = await loader.image(for: .tab(landscape))
        try check(side?.width == 64 && side?.height == 51, "Rotated covers retain their landscape proportions")
        let locked = root.appendingPathComponent("Locked cover.pdf")
        _ = rotated.write(to: locked, withOptions: [.userPasswordOption: "fixture", .ownerPasswordOption: "owner"])
        model.recent.record(locked, id: locked, replacing: nil)
        try check(await loader.image(for: .recent(model.recent.items[0])) == nil, "A password-protected recent file falls back without prompting")
        let missing = root.appendingPathComponent("Unavailable cover.pdf")
        model.recent.record(missing, id: missing, replacing: nil)
        try check(await loader.image(for: .recent(model.recent.items[0])) == nil, "An unavailable recent file falls back")

        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 760, height: 540),
                              styleMask: [.titled], backing: .buffered, defer: false)
        let host = NSHostingView(rootView: ReaderWindow(workspace: model))
        window.contentView = host
        window.makeKeyAndOrderFront(nil)
        defer { window.orderOut(nil) }

        func click(x: CGFloat, fromTop y: CGFloat) async {
            await settle(0.28)
            let point = NSPoint(x: x, y: host.bounds.height - y)
            let time = ProcessInfo.processInfo.systemUptime
            func event(_ type: NSEvent.EventType) -> NSEvent {
                NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: time,
                                   windowNumber: window.windowNumber, context: nil, eventNumber: 1,
                                   clickCount: 1, pressure: type == .leftMouseDown ? 1 : 0)!
            }
            NSApp.sendEvent(event(.leftMouseDown))
            await settle(0.08)
            NSApp.sendEvent(event(.leftMouseUp))
        }

        // Look for the red fixture cover in the sidebar, outside the PDF canvas.
        func sidebarContainsArt() -> Bool {
            host.layoutSubtreeIfNeeded()
            let area = CGRect(x: 0, y: 0, width: 48, height: host.bounds.height)
            guard let bitmap = host.bitmapImageRepForCachingDisplay(in: area) else { return false }
            host.cacheDisplay(in: area, to: bitmap)
            var matches = 0
            for y in stride(from: 0, to: bitmap.pixelsHigh, by: 2) {
                for x in stride(from: 0, to: bitmap.pixelsWide, by: 2) {
                    if let c = bitmap.colorAt(x: x, y: y)?.usingColorSpace(.sRGB),
                       c.redComponent > 0.65 && c.greenComponent < 0.3 && c.blueComponent < 0.25 {
                        matches += 1
                    }
                }
            }
            return matches > 20
        }
        try await wait { sidebarContainsArt() }
        try check(true, "Expanded Open list displays the illustrated book cover")
        await click(x: 204, fromTop: 26)
        try await wait { !model.showsSidebar && model.canvas.frame.width > 690 && sidebarContainsArt() }
        await click(x: 27, fromTop: 73)
        try await wait { model.activeID == cover }
        try check(!model.showsSidebar, "Pressing a collapsed cover switches files and leaves the rail collapsed")
        await click(x: 27, fromTop: 124)
        try await wait { model.activeID == blank }
        try check(!model.showsSidebar, "The collapsed fallback icon also switches files")
        await click(x: 27, fromTop: 26)
        try await wait { model.showsSidebar && model.canvas.frame.width < 600 }
        model.close(cover)
        model.sidebarTab = .recent
        try await wait { sidebarContainsArt() }
        try check(model.activeID == blank, "Recent displays a closed book’s cover without reopening it")
        model.clearRecentHistory()
        try await wait { !sidebarContainsArt() }
        try check(model.recent.items.isEmpty, "Clearing recents removes the visible historical cover")
    }
}
