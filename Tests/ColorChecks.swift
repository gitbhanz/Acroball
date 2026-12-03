import AppKit
import PDFKit
import ScreenCaptureKit

extension ReaderChecks {
    /// The first page mixes vectors and two embedded pictures. The next pages isolate
    /// an image-only scan, an already-dark design, a full-bleed picture, and a rotated crop.
    static func colorFixture(at url: URL) throws {
        var box = CGRect(x: 0, y: 0, width: 400, height: 400)
        let pdf = CGContext(url as CFURL, mediaBox: &box, nil)!
        func picture(scan: Bool, gray: Bool = false) -> CGImage {
            let c = CGContext(data: nil, width: 80, height: 80, bitsPerComponent: 8, bytesPerRow: 320,
                              space: PageContent.sRGB, bitmapInfo: PageContent.rgba)!
            if scan {
                c.setFillColor(red: 0.97, green: 0.95, blue: 0.91, alpha: 1)
                c.fill(CGRect(x: 0, y: 0, width: 80, height: 80))
                c.setFillColor(gray: 0.03, alpha: 1)
                for i in 1...7 { c.fill(CGRect(x: 6, y: i*9, width: 65, height: 2)) }
            } else {
                for i in 0..<80 {
                    let v = CGFloat(i) / 80
                    c.setFillColor(red: v, green: gray ? v : 0.44, blue: gray ? v : 0.73, alpha: 1)
                    c.fill(CGRect(x: i, y: 0, width: 1, height: 80))
                }
            }
            return c.makeImage()!
        }
        for i in 0..<5 {
            pdf.beginPDFPage(nil)
            pdf.setFillColor(gray: i == 2 ? 0.12 : 1, alpha: 1)
            pdf.fill(box)
            if i == 0 || i == 4 {
                pdf.setFillColor(gray: 0, alpha: 1)
                pdf.fill(CGRect(x: 20, y: 304, width: 100, height: 48))
                pdf.setFillColor(red: 0.02, green: 0.1, blue: 0.8, alpha: 1)
                pdf.fill(CGRect(x: 170, y: 304, width: 110, height: 48))
                pdf.draw(picture(scan: false), in: CGRect(x: 30,y: 50,width: 112,height: 98))
                pdf.draw(picture(scan: false, gray: true), in: CGRect(x: 220,y: 50,width: 112,height: 98))
            } else if i != 2 { pdf.draw(picture(scan: i == 1), in: box) }
            pdf.endPDFPage()
        }
        pdf.closePDF()
        let doc = PDFDocument(url: url)!
        let last = doc.page(at: 4)!
        last.setBounds(CGRect(x: 12,y: 18,width: 364,height: 355), for: .cropBox)
        last.rotation = 90
        let annotation = PDFAnnotation(bounds: CGRect(x: 300,y: 283,width: 50,height: 28), forType: .square, withProperties: nil)
        annotation.interiorColor = .systemRed
        doc.page(at: 0)!.addAnnotation(annotation)
        try doc.dataRepresentation()!.write(to: url, options: .atomic)
    }

    @MainActor static func captureReaderWindow(_ window: NSWindow, size: CGSize) async throws -> CGImage {
        let windows = try await SCShareableContent.currentProcess.windows
        guard let own = windows.first(where: { $0.windowID == CGWindowID(window.windowNumber) }) else {
            throw Failure(description: "The test window is unavailable")
        }
        let config = SCStreamConfiguration()
        config.width = Int(size.width); config.height = Int(size.height)
        config.showsCursor = false; config.ignoreShadowsSingleWindow = true
        config.colorSpaceName = CGColorSpace.sRGB
        let filter = SCContentFilter(desktopIndependentWindow: own)
        func capture() async throws -> CGImage {
            // ScreenCaptureKit can transiently fail to start this window's stream during a repaint.
            for _ in 0..<3 {
                do { return try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config) }
                catch let error as NSError where error.domain == SCStreamErrorDomain && error.code == -3811 {
                    await settle(0.3)
                }
            }
            return try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
        }
        return try await capture()
    }

    @MainActor static func colorChecks(in root: URL, model: Workspace, window: NSWindow) async throws {
        let url = root.appendingPathComponent("Color proof.pdf")
        try colorFixture(at: url)
        let originalBytes = try Data(contentsOf: url)
        model.enqueue([url])
        try await wait { !model.opening }
        window.makeKeyAndOrderFront(nil)
        model.fit(.single)
        let view = model.canvas
        let doc = view.document!
        func snap(_ index: Int) -> NSBitmapImageRep {
            let page = doc.page(at: index)!
            return NSBitmapImageRep(cgImage: view.colors.thumbnail(page, palette: PagePalette(mode: model.theme, adjustments: model.fileDisplay))!)
        }
        func rgb(_ rep: NSBitmapImageRep, _ x: Double, _ y: Double) -> SIMD3<Double> {
            let area = CGRect(x: Int(x * Double(rep.pixelsWide)), y: Int(y * Double(rep.pixelsHigh)), width: 1, height: 1)
            let sample = rep.cgImage!.cropping(to: area)!
            let ctx = CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                space: PageContent.sRGB, bitmapInfo: PageContent.rgba)!
            ctx.draw(sample, in: CGRect(x: 0,y: 0,width: 1,height: 1))
            let value = ctx.data!.assumingMemoryBound(to: UInt8.self)
            return SIMD3(Double(value[0]),Double(value[1]),Double(value[2])) / 255
        }
        func delta(_ a: SIMD3<Double>, _ b: SIMD3<Double>) -> Double { max(abs(a.x-b.x),abs(a.y-b.y),abs(a.z-b.z)) }
        func has(_ rep: NSBitmapImageRep, _ target: SIMD3<Double>, at x: Double, _ y: Double) -> Bool {
            delta(rgb(rep,x,y),target) < 0.035
        }
        func actualPaper() async throws -> SIMD3<Double> {
            let shot = try await captureReaderWindow(window, size: view.bounds.size)
            let rep = NSBitmapImageRep(cgImage: shot)
            let p = view.convert(CGPoint(x: 200, y: 200), from: doc.page(at: 0)!)
            return rgb(rep,p.x/view.bounds.width,(view.isFlipped ? p.y : view.bounds.height-p.y)/view.bounds.height)
        }
        model.theme = .light
        await settle(0.25)
        let light = snap(0), rotatedOriginal = snap(4)
        let darkPaper = SIMD3<Double>(32,34,38)/255
        let sepiaPaper = SIMD3<Double>(242,229,207)/255
        model.theme = .dark
        await settle(0.6)
        let dark = snap(0)
        try check(has(dark,darkPaper,at: 0.5,0.5), "Default dark paper hits the chosen sRGB palette")
        let displayedDark = try await actualPaper()
        try check(delta(displayedDark,darkPaper) < 0.045, "Light to Dark repaints the composited native window: \(displayedDark)")
        // NSBitmapImageRep.colorAt uses row order (top to bottom).
        try check(rgb(dark,0.15,0.18).min() > 0.82, "Black vector ink becomes near-white")
        let link = rgb(dark,0.52,0.18)
        try check(link.z > link.x && link.z > link.y, "Blue diagram or link retains its hue on dark paper")
        for x in [0.20, 0.68] {
            try check(delta(rgb(light,x,0.72),rgb(dark,x,0.72)) < 0.035, "Embedded photo pixels retain original color and grayscale tones")
        }
        let oldPhoto = rgb(light,0.20,0.72)
        try check(oldPhoto.z > 0.60 && oldPhoto.y < 0.55, "Photo proof samples fall inside the color image")
        let rotated = snap(4)
        var picturePixels = 0, preserved = 0
        for y in stride(from: 0.03, to: 0.98, by: 0.03) {
            for x in stride(from: 0.03, to: 0.98, by: 0.03) {
                let o = rgb(rotatedOriginal,x,y)
                if o.z > 0.65 && o.z < 0.8 && o.y > 0.38 && o.y < 0.49 {
                    picturePixels += 1
                    if delta(o,rgb(rotated,x,y)) < 0.06 { preserved += 1 }
                }
            }
        }
        try check(picturePixels > 12 && Double(preserved)/Double(picturePixels) > 0.9, "Rotated and cropped photo boundaries stay aligned (\(preserved)/\(picturePixels))")
        try check(rgb(snap(1),0.02,0.02).max() < 0.28, "Image-only scanned paper enters dark mode")
        try check(abs(rgb(snap(2),0.5,0.5).x-0.12) < 0.10, "Already-dark pages stay dark")
        try check(rgb(snap(3),0.5,0.5).z > 0.65, "Full-bleed photographs keep their original colors")
        model.theme = .sepia
        await settle(0.45)
        try check(delta(try await actualPaper(),sepiaPaper)<0.05 && has(snap(0),sepiaPaper,at: 0.5,0.5), "Sepia paper is visible in the live page and thumbnail")
        model.adjust(FileDisplay(brightness: -15))
        await settle(0.3)
        let dim = try await actualPaper()
        try check(delta(dim,sepiaPaper) > 0.1, "Brightness alone dims the rendered paper")
        model.adjust(FileDisplay(contrast: 78))
        await settle(0.3)
        try check(delta(try await actualPaper(),sepiaPaper) > 0.05, "Contrast alone moves the paper toward the midpoint")
        model.adjust(FileDisplay(brightness: -15, contrast: 78))
        await settle(0.4)
        let adjusted = rgb(snap(0),0.5,0.5)
        try check(delta(try await actualPaper(),adjusted)<0.05 && delta(adjusted,sepiaPaper)>0.10, "Brightness and contrast update the live PDF")
        let other = model.tabs.first(where: { $0.id != url })!.id
        model.select(other)
        try check(model.fileDisplay == FileDisplay(), "Display adjustments are isolated by file")
        model.close(url)
        model.enqueue([url])
        try await wait { !model.opening }
        try check(model.fileDisplay == FileDisplay(brightness:-15,contrast:78), "File adjustments persist after reopening")
        model.adjust(FileDisplay(originalColors: true))
        try check(rgb(snap(0),0.5,0.5).min() > 0.98, "Original-color override bypasses the theme")
        model.adjust(FileDisplay(brightness:900,contrast:-100))
        try check(model.fileDisplay.brightness == 25 && model.fileDisplay.contrast == 65, "Out-of-range preferences are bounded")
        model.adjust(FileDisplay())
        let handler = NSSelectorFromString("PDFViewWillClickOnLink:withURL:")
        try check(model.responds(to: handler) &&
                  Workspace.isAllowedExternalLink(URL(string: "https://example.org/article")!) &&
                  !Workspace.isAllowedExternalLink(URL(fileURLWithPath: "/tmp/other")) &&
                  !Workspace.isAllowedExternalLink(URL(string: "custom-app://run")!), "PDF links permit ordinary web links and block local files and arbitrary app schemes")
        try check(tryData(url) == originalBytes, "Source PDF bytes remain identical")
    }
    private static func tryData(_ url: URL) -> Data? { try? Data(contentsOf: url) }
}
