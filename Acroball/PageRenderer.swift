import AppKit
import PDFKit

/// PDFKit owns scrolling, zoom, annotations, and text selection. Only a requested
/// display tile is recolored. The PDF and its associated color profiles stay intact.
final class PageRenderer {
    private let profiles = NSCache<PDFPage, PageContent>()
    private let lock = NSLock()
    private var mapping = ColorMapping(.neutral)

    init() { profiles.countLimit = 64 }
    func discardProfiles() { profiles.removeAllObjects() }

    @discardableResult
    func configure(_ palette: PagePalette) -> Bool {
        lock.withLock {
            guard mapping.palette != palette else { return false }
            mapping = ColorMapping(palette)
            return true
        }
    }

    static func size(_ page: PDFPage, box: PDFDisplayBox) -> CGSize {
        let s = page.bounds(for: box).size
        return page.rotation % 180 == 0 ? s : CGSize(width: s.height, height: s.width)
    }

    private func profile(for page: PDFPage, size: CGSize) -> PageContent? {
        if let saved = profiles.object(forKey: page) { return saved }
        guard let ref = page.pageRef else { return nil }
        let info = PageContent(ref, size: size, box: .cropBox)
        profiles.setObject(info, forKey: page)
        return info
    }

    func draw(_ page: PDFPage, in context: CGContext, box: PDFDisplayBox,
              palette: PagePalette? = nil, original: (CGContext) -> Void) {
        let map = lock.withLock {
            palette.flatMap { $0 == mapping.palette ? nil : ColorMapping($0) } ?? mapping
        }
        guard !map.palette.isIdentity else { original(context); return }
        let size = Self.size(page, box: box)
        let full = CGRect(origin: .zero, size: size)
        let area = context.boundingBoxOfClipPath.intersection(full)
        guard !area.isEmpty, !area.isNull else { return }
        let info = map.palette.recolors ? profile(for: page, size: size) : nil
        let preserve = !map.palette.recolors || info?.keepOriginal != false
        if preserve && map.palette.adjustments.brightness == 0 && map.palette.adjustments.contrast == 100 {
            original(context); return
        }

        // Align the bitmap to Quartz's device grid. A large/zoomed page never needs
        // a full-resolution page bitmap; the caller normally requests one PDFKit tile.
        let scaleX = hypot(context.ctm.a, context.ctm.b), scaleY = hypot(context.ctm.c, context.ctm.d)
        guard scaleX.isFinite, scaleY.isFinite, scaleX > 0, scaleY > 0 else { original(context); return }
        let pixels = area.applying(CGAffineTransform(scaleX: scaleX, y: scaleY)).integral
        guard pixels.width.isFinite, pixels.height.isFinite, pixels.width > 0, pixels.height > 0,
              pixels.width <= 16384, pixels.height <= 16384 else { original(context); return }
        let photoRects = info?.photographs ?? []
        let adjustsPhotos = map.palette.adjustments.brightness != 0 || map.palette.adjustments.contrast != 100
        for py in stride(from: 0, to: Int(pixels.height), by: 1024) {
            for px in stride(from: 0, to: Int(pixels.width), by: 1024) {
                let w = min(1024, Int(pixels.width) - px), h = min(1024, Int(pixels.height) - py)
                let tile = CGRect(x: (pixels.minX + CGFloat(px)) / scaleX, y: (pixels.minY + CGFloat(py)) / scaleY,
                                  width: CGFloat(w) / scaleX, height: CGFloat(h) / scaleY)
                guard let bitmap = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8,
                                             bytesPerRow: w * 4, space: PageContent.sRGB, bitmapInfo: PageContent.rgba),
                      let bytes = bitmap.data?.assumingMemoryBound(to: UInt8.self) else { original(context); return }
                bitmap.setFillColor(gray: 1, alpha: 1)
                bitmap.fill(CGRect(x: 0,y: 0,width: w,height: h))
                bitmap.scaleBy(x: scaleX, y: scaleY)
                bitmap.translateBy(x: -tile.minX, y: -tile.minY)
                original(bitmap)
                // Convert protected image bounds once per tile. Complex image-heavy pages
                // fall back to original colors before building a large placement list.
                let protected = photoRects.compactMap { rect -> CGRect? in
                    let r = rect.intersection(tile)
                    guard !r.isNull, !r.isEmpty else { return nil }
                    return CGRect(x: (r.minX-tile.minX)*scaleX, y: (tile.maxY-r.maxY)*scaleY,
                                  width: r.width*scaleX, height: r.height*scaleY).integral
                }
                var mask = [UInt8](repeating: 0, count: protected.isEmpty ? 0 : w*h)
                for rect in protected {
                    let x0 = max(0,min(w,Int(rect.minX))), x1 = max(x0,min(w,Int(rect.maxX)))
                    for y in max(0,min(h,Int(rect.minY)))..<max(0,min(h,Int(rect.maxY))) {
                        mask.withUnsafeMutableBytes { buf in
                            _ = memset(buf.baseAddress! + y*w + x0, 1, x1-x0)
                        }
                    }
                }
                for i in 0..<w*h {
                    let originalPixel = preserve || (!mask.isEmpty && mask[i] != 0)
                    if originalPixel && !adjustsPhotos { continue }
                    let p = bytes.advanced(by: i * 4)
                    let c = map.color(p[0], p[1], p[2], preserve: originalPixel)
                    p[0] = c.x; p[1] = c.y; p[2] = c.z
                }
                if let image = bitmap.makeImage() {
                    context.saveGState()
                    context.interpolationQuality = .none
                    context.draw(image, in: tile)
                    context.restoreGState()
                } else { original(context); return }
            }
        }
    }

    func thumbnail(_ page: PDFPage, palette: PagePalette,
                   limit: CGSize = CGSize(width: 196, height: 220), skipBlank: Bool = false) -> CGImage? {
        let size = Self.size(page, box: .cropBox)
        guard size.width.isFinite, size.height.isFinite, size.width > 0, size.height > 0 else { return nil }
        let scale = min(limit.width / size.width, limit.height / size.height)
        guard scale.isFinite, scale > 0 else { return nil }
        guard let ctx = CGContext(data: nil, width: max(1, Int((size.width*scale).rounded())),
                                  height: max(1, Int((size.height*scale).rounded())), bitsPerComponent: 8,
                                  bytesPerRow: 0, space: PageContent.sRGB, bitmapInfo: PageContent.rgba) else { return nil }
        ctx.scaleBy(x: scale, y: scale)
        draw(page, in: ctx, box: .cropBox, palette: palette) { target in
            target.setFillColor(gray: 1, alpha: 1)
            target.fill(CGRect(origin: .zero, size: size))
            page.draw(with: .cropBox, to: target)
        }
        if skipBlank && !Self.hasMarks(ctx) { return nil }
        return ctx.makeImage()
    }

    private static func hasMarks(_ bitmap: CGContext) -> Bool {
        guard let bytes = bitmap.data?.assumingMemoryBound(to: UInt8.self) else { return false }
        // Ignore nearly white paper and isolated scan noise at sidebar resolution.
        var marks = 0
        for y in 0..<bitmap.height {
            let row = bytes.advanced(by: y * bitmap.bytesPerRow)
            for x in 0..<bitmap.width {
                let pixel = row.advanced(by: x * 4)
                if min(pixel[0], pixel[1], pixel[2]) < 235 {
                    marks += 1
                    if marks == 4 { return true }
                }
            }
        }
        return false
    }
}
