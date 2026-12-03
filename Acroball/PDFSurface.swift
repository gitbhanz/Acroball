import PDFKit
import SwiftUI

enum PageLayout: String, Codable {
    case single, spread
}

struct ReadingPlace: Codable, Equatable {
    var page = 0
    var point: CGPoint?
    var layout: PageLayout = .single
    // A nil zoom follows the available space whenever the window changes size.
    var zoom: CGFloat?
}

final class ReadingView: PDFView {
    let colors = PageRenderer()
    private var preference = ReaderAppearance.system
    private var adjustments = FileDisplay()
    private var refreshTask: DispatchWorkItem?
    private(set) var refreshingColors = false

    func setColors(_ preference: ReaderAppearance, _ adjustments: FileDisplay, replacingDocument: Bool = false) {
        self.preference = preference
        self.adjustments = adjustments
        updatePageColors(replacingDocument: replacingDocument)
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updatePageColors()
    }

    private func updatePageColors(replacingDocument: Bool = false) {
        if replacingDocument { refreshTask?.cancel() }
        let isDark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        let mode = preference == .system ? (isDark ? ReaderAppearance.dark : .light) : preference
        guard colors.configure(PagePalette(mode: mode, adjustments: adjustments)), !replacingDocument, document != nil else { return }
        refreshTask?.cancel()
        let task = DispatchWorkItem { [weak self] in
            guard let self else { return }
            guard let doc = self.document, let place = self.place() else { return }
            let selection = self.currentSelection
            self.refreshingColors = true
            // PDFKit caches tiles outside the NSView display tree. Rebind the same
            // document to discard stale tiles without reparsing or changing the PDF.
            self.document = nil
            self.document = doc
            self.restore(place)
            if let selection { self.setCurrentSelection(selection, animate: false) }
            self.refreshingColors = false
        }
        refreshTask = task
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.075, execute: task)
    }

    override func draw(_ page: PDFPage, to context: CGContext) {
        colors.draw(page, in: context, box: displayBox) { super.draw(page, to: $0) }
    }

    var fitted = true
    var onMagnify: (() -> Void)?

    override func magnify(with event: NSEvent) {
        fitted = false
        super.magnify(with: event)
        onMagnify?()
    }

    override func setFrameSize(_ newSize: NSSize) {
        let changed = frame.size != newSize
        super.setFrameSize(newSize)
        if changed { fitPage() }
    }

    func apply(layout: PageLayout, zoom: CGFloat?, page: PDFPage?) {
        fitted = false
        displayMode = layout == .single ? .singlePageContinuous : .twoUpContinuous
        displaysAsBook = false
        if let zoom { scaleFactor = zoom }
        fitted = zoom == nil
        fitPage(page)
    }

    func fitPage(_ target: PDFPage? = nil) {
        guard fitted, bounds.width > 48, bounds.height > 48,
              let doc = document, let page = target ?? currentPage ?? doc.page(at: 0) else { return }
        let spread = displayMode == .twoUpContinuous
        let index = doc.index(for: page)
        guard index != NSNotFound else { return }
        let first = spread ? index - index % 2 : index
        let pages = (first..<min(doc.pageCount, first + (spread ? 2 : 1))).compactMap { doc.page(at: $0) }
        let sizes = pages.map { page -> CGSize in
            let size = page.bounds(for: displayBox).size
            return page.rotation % 180 == 0 ? size : CGSize(width: size.height, height: size.width)
        }
        // PDFKit reserves two equal-width columns, even for mixed rotations or an odd final page.
        let width = (sizes.map(\.width).max() ?? 0) * (spread && doc.pageCount > 1 ? 2 : 1)
        let height = sizes.map(\.height).max() ?? 0
        guard width > 0, height > 0 else { return }
        let horizontalMargin: CGFloat = spread ? 48 : 32
        let fit = min((bounds.width - horizontalMargin) / width, (bounds.height - 32) / height)
        if fit > 0, abs(scaleFactor - fit) > 0.0005 { scaleFactor = fit }
    }

    func restore(_ place: ReadingPlace) {
        guard let doc = document, doc.pageCount > 0,
              let page = doc.page(at: min(max(0, place.page), doc.pageCount - 1)) else { return }
        apply(layout: place.layout, zoom: place.zoom, page: page)
        layoutDocumentView()
        if let p = place.point, p.x.isFinite, p.y.isFinite {
            go(to: PDFDestination(page: page, at: p))
        } else {
            go(to: page)
        }
    }

    func place() -> ReadingPlace? {
        guard let doc = document, let page = currentDestination?.page ?? currentPage else { return nil }
        let index = doc.index(for: page)
        guard index != NSNotFound else { return nil }
        return ReadingPlace(page: index, point: currentDestination?.point,
                            layout: displayMode == .twoUpContinuous ? .spread : .single,
                            zoom: fitted ? nil : scaleFactor)
    }
}

struct PDFSurface: NSViewRepresentable {
    let reader: ReadingView
    func makeNSView(context: Context) -> ReadingView { reader }
    func updateNSView(_ view: ReadingView, context: Context) {}
}

struct ThumbnailStrip: View {
    @ObservedObject var workspace: Workspace
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 10) {
                    ForEach(0..<workspace.pageCount, id: \.self) { index in
                        PageThumbnail(workspace: workspace, index: index, scheme: scheme)
                            .id(index)
                    }
                }.padding(.vertical, 8)
            }
            .onAppear { proxy.scrollTo(max(0, workspace.pageNumber - 1), anchor: .center) }
            .onChange(of: workspace.pageNumber) { _, number in proxy.scrollTo(max(0, number - 1), anchor: .center) }
        }
    }
}

private struct ThumbnailRequest: Equatable {
    let url: URL?
    let palette: PagePalette
}

private struct PageThumbnail: View {
    @ObservedObject var workspace: Workspace
    let index: Int
    let scheme: ColorScheme
    @State private var preview: CGImage?

    private var request: ThumbnailRequest {
        let mode = workspace.theme == .system ? (scheme == .dark ? ReaderAppearance.dark : .light) : workspace.theme
        return ThumbnailRequest(url: workspace.activeID, palette: PagePalette(mode: mode, adjustments: workspace.fileDisplay))
    }

    var body: some View {
        Button { workspace.go(to: index + 1) } label: {
            VStack(spacing: 3) {
                if let preview {
                    Image(decorative: preview, scale: 2).resizable().scaledToFit()
                        .frame(maxWidth: 98, maxHeight: 110)
                } else { Color.clear.frame(width: 80, height: 106) }
                Text("\(index + 1)").font(.caption2).monospacedDigit()
            }
            .padding(4)
            .background(index + 1 == workspace.pageNumber ? Color.primary.opacity(0.10) : .clear,
                        in: RoundedRectangle(cornerRadius: 5))
        }
        .buttonStyle(.plain).accessibilityLabel("Page \(index + 1)")
        .accessibilityAddTraits(index + 1 == workspace.pageNumber ? .isSelected : [])
        .task(id: request) {
            guard let page = workspace.canvas.document?.page(at: index) else { preview = nil; return }
            let palette = request.palette
            // Coalesce adjustments and avoid generating previews scrolled past immediately.
            try? await Task.sleep(for: .milliseconds(55))
            guard !Task.isCancelled else { return }
            let renderer = workspace.canvas.colors
            let image = await Task.detached(priority: .utility) { renderer.thumbnail(page, palette: palette) }.value
            if !Task.isCancelled { preview = image }
        }
    }
}
