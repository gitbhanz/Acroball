import CoreGraphics
import Foundation

/// A small paper sample distinguishes printed scans from photographic pages.
/// Image placement comes from Quartz's PDF scanner, including nested Form XObjects.
final class PageContent {
    let keepOriginal: Bool
    let photographs: [CGRect]
    static let sRGB = CGColorSpace(name: CGColorSpace.sRGB)!
    static let rgba = CGImageAlphaInfo.noneSkipLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue

    init(_ page: CGPDFPage, size: CGSize, box: CGPDFBox) {
        let side = 96
        let full = CGRect(origin: .zero, size: size)
        guard let ctx = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8,
                                  bytesPerRow: side * 4, space: Self.sRGB, bitmapInfo: Self.rgba),
              let data = ctx.data?.assumingMemoryBound(to: UInt8.self),
              full.width > 0, full.height > 0 else {
            keepOriginal = true; photographs = []; return
        }
        let transform = page.getDrawingTransform(box, rect: full, rotate: 0, preserveAspectRatio: true)
        ctx.setFillColor(gray: 1, alpha: 1)
        ctx.fill(CGRect(x: 0, y: 0, width: side, height: side))
        ctx.scaleBy(x: CGFloat(side) / full.width, y: CGFloat(side) / full.height)
        ctx.concatenate(transform)
        ctx.drawPDFPage(page)

        func sample(_ rect: CGRect) -> (paper: Double, dark: Double, edgeDark: Double) {
            let clipped = rect.intersection(full)
            guard !clipped.isNull, !clipped.isEmpty else { return (0, 0, 0) }
            let x0 = max(0, min(side - 1, Int(clipped.minX / full.width * CGFloat(side))))
            let x1 = max(x0 + 1, min(side, Int(ceil(clipped.maxX / full.width * CGFloat(side)))))
            let y0 = max(0, min(side - 1, Int((1 - clipped.maxY / full.height) * CGFloat(side))))
            let y1 = max(y0 + 1, min(side, Int(ceil((1 - clipped.minY / full.height) * CGFloat(side)))))
            var light = 0, dark = 0, edge = 0, edgeDark = 0
            for y in y0..<y1 {
                for x in x0..<x1 {
                    let p = data.advanced(by: (y * side + x) * 4)
                    let low = Int(min(p[0], p[1], p[2])), high = Int(max(p[0], p[1], p[2]))
                    if low >= 176 && high >= 202 && high - low <= 66 { light += 1 }
                    let isDark = (54 * Int(p[0]) + 183 * Int(p[1]) + 19 * Int(p[2])) / 256 < 88
                    if isDark { dark += 1 }
                    if x == x0 || x == x1-1 || y == y0 || y == y1-1 {
                        edge += 1
                        if isDark { edgeDark += 1 }
                    }
                }
            }
            let n = Double((x1-x0)*(y1-y0))
            return (Double(light)/n, Double(dark)/n, Double(edgeDark)/Double(max(1,edge)))
        }

        let pageSample = sample(full)
        if pageSample.dark > 0.55 && pageSample.edgeDark > 0.55 {
            keepOriginal = true; photographs = []; return
        }
        let placements = PDFImages.on(page)
        guard let placements else { keepOriginal = true; photographs = []; return }
        var photos = [CGRect]()
        for placement in placements {
            let rect = placement.applying(transform).intersection(full)
            guard !rect.isNull, !rect.isEmpty else { continue }
            let area = rect.width * rect.height / (full.width * full.height)
            // Treat small embedded images as artwork. A page-filling image with mostly
            // neutral, pale paper is usually a scan, including scans with an OCR text layer.
            if area > 0.55 && sample(rect).paper > 0.54 { continue }
            if area > 0.98 { keepOriginal = true; photographs = []; return }
            photos.append(rect)
        }
        keepOriginal = false
        photographs = photos
    }
}

private final class PDFImages {
    private var transforms = [CGAffineTransform]()
    private var current: CGAffineTransform
    private let depth: Int
    private final class Result {
        var rectangles = [CGRect]()
        var uncertain = false
        var forms = 0
    }
    private let result: Result
    private init(_ current: CGAffineTransform, _ depth: Int, _ result: Result) {
        self.current = current; self.depth = depth; self.result = result
    }

    static func on(_ page: CGPDFPage) -> [CGRect]? {
        let result = Result()
        let stream = CGPDFContentStreamCreateWithPage(page)
        defer { CGPDFContentStreamRelease(stream) }
        PDFImages(.identity, 0, result).scan(stream)
        return result.uncertain ? nil : result.rectangles
    }

    private static func state(_ raw: UnsafeMutableRawPointer?) -> PDFImages {
        Unmanaged<PDFImages>.fromOpaque(raw!).takeUnretainedValue()
    }

    private func scan(_ stream: CGPDFContentStreamRef) {
        let table = CGPDFOperatorTableCreate()!
        defer { CGPDFOperatorTableRelease(table) }
        CGPDFOperatorTableSetCallback(table, "q") { _, info in
            let s = PDFImages.state(info)
            if s.transforms.count < 128 { s.transforms.append(s.current) } else { s.result.uncertain = true }
        }
        CGPDFOperatorTableSetCallback(table, "Q") { _, info in
            let s = PDFImages.state(info)
            if let last = s.transforms.popLast() { s.current = last }
        }
        CGPDFOperatorTableSetCallback(table, "cm") { scanner, info in
            var n = [CGFloat](repeating: 0, count: 6)
            for i in (0..<6).reversed() { guard CGPDFScannerPopNumber(scanner, &n[i]) else { return } }
            let s = PDFImages.state(info)
            s.current = CGAffineTransform(a: n[0], b: n[1], c: n[2], d: n[3], tx: n[4], ty: n[5]).concatenating(s.current)
        }
        CGPDFOperatorTableSetCallback(table, "Do") { scanner, info in
            let s = PDFImages.state(info)
            guard !s.result.uncertain else { return }
            var name: UnsafePointer<CChar>?
            var obj: CGPDFStreamRef?
            let parent = CGPDFScannerGetContentStream(scanner)
            guard CGPDFScannerPopName(scanner, &name), let name,
                  let resource = CGPDFContentStreamGetResource(parent, "XObject", name),
                  CGPDFObjectGetValue(resource, .stream, &obj), let obj,
                  let dict = CGPDFStreamGetDictionary(obj) else { return }
            var kind: UnsafePointer<CChar>?
            guard CGPDFDictionaryGetName(dict, "Subtype", &kind), let kind else { return }
            if strcmp(kind,"Image") == 0 {
                var mask: CGPDFBoolean = 0
                if CGPDFDictionaryGetBoolean(dict, "ImageMask", &mask), mask != 0 { return }
                s.recordImage()
            } else if strcmp(kind,"Form") == 0 {
                guard s.depth < 12 && s.result.forms < 256 else { s.result.uncertain = true; return }
                s.result.forms += 1
                var resources: CGPDFDictionaryRef?, values: CGPDFArrayRef?
                CGPDFDictionaryGetDictionary(dict, "Resources", &resources)
                var matrix = CGAffineTransform.identity
                if CGPDFDictionaryGetArray(dict,"Matrix",&values), let values, CGPDFArrayGetCount(values) == 6 {
                    var n = [CGFloat](repeating: 0, count: 6)
                    for i in 0..<6 { guard CGPDFArrayGetNumber(values,i,&n[i]) else { return } }
                    matrix = CGAffineTransform(a:n[0],b:n[1],c:n[2],d:n[3],tx:n[4],ty:n[5])
                }
                let form = CGPDFContentStreamCreateWithStream(obj, resources ?? dict, parent)
                defer { CGPDFContentStreamRelease(form) }
                PDFImages(matrix.concatenating(s.current), s.depth + 1, s.result).scan(form)
            }
        }
        CGPDFOperatorTableSetCallback(table, "BI") { _, info in PDFImages.state(info).recordImage() }
        let scanner = CGPDFScannerCreate(stream, table, Unmanaged.passUnretained(self).toOpaque())
        defer { CGPDFScannerRelease(scanner) }
        if !CGPDFScannerScan(scanner) { result.uncertain = true }
    }

    private func recordImage() {
        guard result.rectangles.count < 512 else { result.uncertain = true; return }
        let rect = CGRect(x: 0, y: 0, width: 1, height: 1).applying(current)
        guard [rect.origin.x,rect.origin.y,rect.width,rect.height].allSatisfy(\.isFinite) else { result.uncertain = true; return }
        result.rectangles.append(rect)
    }
}
