import PDFKit

class ReaderDocumentDelegate: NSObject, PDFDocumentDelegate {
    static let drawingOnly = ReaderDocumentDelegate()

    static func open(_ url: URL) -> PDFDocument? {
        let document = PDFDocument(url: url)
        document?.delegate = drawingOnly
        return document
    }

    func `class`(forAnnotationType type: String) -> AnyClass {
        // PDFKit supplies "Link" here while PDFAnnotationSubtype.link uses "/Link".
        type == "Link" || type == PDFAnnotationSubtype.link.rawValue ? ReadingLink.self : PDFAnnotation.self
    }
}

private final class ReadingLink: PDFAnnotation {
    override func draw(with box: PDFDisplayBox, in context: CGContext) {
        let border = self.border
        if border?.style == .underline {
            super.draw(with: box, in: context)
            return
        }
        guard hasAppearanceStream else { return }
        // An author's link appearance can contain a label or image inside its border.
        context.saveGState()
        defer { context.restoreGState() }
        if let width = border?.lineWidth, width.isFinite, width > 0 {
            guard bounds.width > 2 * width, bounds.height > 2 * width else { return }
            context.clip(to: bounds.insetBy(dx: width, dy: width))
        }
        super.draw(with: box, in: context)
    }
}
