import AppKit
import PDFKit
import simd

private final class LinkClickRecorder: NSObject, PDFViewDelegate {
    var url: URL?
    func pdfViewWillClick(onLink sender: PDFView, with url: URL) { self.url = url }
}

extension ReaderChecks {
    @MainActor static func linkChecks(in root: URL, model: Workspace, window: NSWindow) async throws {
        // The fixture has /Border, /BS, and /AP links, an unrelated square annotation,
        // and a blue rectangle painted directly onto the page.
        let fixture = URL(fileURLWithPath: "Tests/Fixtures/LinkStyles.pdf")
        let url = root.appendingPathComponent("Link styles.pdf")
        let original = try Data(contentsOf: fixture)
        try original.write(to: url, options: .atomic)
        model.enqueue([url])
        try await wait { !model.opening }
        model.fit(.single)
        model.go(to: 1)
        let view = model.canvas
        let page = view.document!.page(at: 0)!
        for theme in [ReaderAppearance.light, .dark, .sepia] {
            model.theme = theme
            await settle(0.8)
            let image = try await captureReaderWindow(window, size: view.bounds.size)
            let rep = NSBitmapImageRep(cgImage: image)
            func color(_ x: CGFloat, _ y: CGFloat) -> SIMD3<Double> {
                let pt = view.convert(CGPoint(x: x, y: y), from: page)
                let bitmapY = view.isFlipped ? pt.y : view.bounds.height - pt.y
                let c = rep.colorAt(x: Int(pt.x), y: Int(bitmapY))!.usingColorSpace(.sRGB)!
                return SIMD3(c.redComponent, c.greenComponent, c.blueComponent)
            }
            let paper = color(200, 60)
            let edges = [172.5, 127.5, 82.5].map { color(105, $0) }
            try check(edges.allSatisfy { simd_distance($0, paper) < 0.06 },
                      "Plain, styled and appearance-stream link borders disappear in " + theme.label)
            let square = color(200, 173.5), drawing = color(195, 116), icon = color(130, 71)
            try check([square, drawing, icon].allSatisfy { simd_distance($0, paper) > 0.12 },
                      "Square annotations, page artwork and linked button artwork survive in " + theme.label)
        }

        let webPoint = view.convert(CGPoint(x: 62, y: 157), from: page)
        let area = view.areaOfInterest(for: webPoint)
        try check(area.contains(.linkArea) && page.annotation(at: CGPoint(x: 62, y: 157))?.url?.scheme == "https",
                  "The borderless web link still has a native link target")
        view.setCursorFor(area)
        try check(NSCursor.current == .pointingHand, "Hovering a web link uses the system pointing hand")
        let recorder = LinkClickRecorder()
        view.delegate = recorder
        defer { view.delegate = model }
        func activate(at point: CGPoint) throws {
            guard let action = page.annotation(at: point)?.action else {
                throw Failure(description: "Link at expected coordinates has no action")
            }
            view.perform(action)
        }
        try activate(at: CGPoint(x: 62, y: 157))
        await settle()
        try check(recorder.url?.absoluteString == "https://reader-check.invalid/reference",
                  "Activating the borderless web link reaches the URL delegate")
        try activate(at: CGPoint(x: 64, y: 111))
        await settle()
        try check(view.currentPage === view.document?.page(at: 1), "Activating the borderless chapter link goes to page two")
        try check(try Data(contentsOf: url) == original, "Reading links leaves the source PDF byte-for-byte intact")
    }
}
