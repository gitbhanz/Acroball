import PDFKit
import SwiftUI

// This slot lives only as long as its open tab. Copies of ReaderTab share it.
final class CoverSlot {
    fileprivate enum State { case pending, ready(CGImage?) }
    fileprivate var state = State.pending
}

enum CoverSource {
    case tab(ReaderTab)
    case recent(RecentFile)
}

// Serialize cover drawing off the main actor, including when many files open at once.
actor CoverLoader {
    static let shared = CoverLoader()
    private let renderer = PageRenderer()

    func image(for source: CoverSource) -> CGImage? {
        guard !Task.isCancelled else { return nil }
        switch source {
        case .tab(let tab):
            if case .ready(let image) = tab.cover.state { return image }
            let image = render(tab.document)
            tab.cover.state = .ready(image)
            return image
        case .recent(let file):
            guard let url = file.resolve(), url.isFileURL else { return nil }
            let access = DocumentAccess(url)
            return withExtendedLifetime(access) {
                guard let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .ubiquitousItemDownloadingStatusKey]),
                      values.isRegularFile == true, values.ubiquitousItemDownloadingStatus != .notDownloaded,
                      let document = ReaderDocumentDelegate.open(url) else { return nil }
                return render(document)
            }
        }
    }

    private func render(_ document: PDFDocument) -> CGImage? {
        guard !document.isLocked, document.pageCount > 0, let page = document.page(at: 0) else { return nil }
        return renderer.thumbnail(page, palette: .neutral, limit: CGSize(width: 64, height: 80), skipBlank: true)
    }
}

struct DocumentCover: View {
    let source: CoverSource
    let size: CGSize
    @State private var image: CGImage?

    var body: some View {
        Group {
            if let image {
                Image(decorative: image, scale: 2).resizable().scaledToFit()
                    .clipShape(RoundedRectangle(cornerRadius: 2))
                    .overlay { RoundedRectangle(cornerRadius: 2).strokeBorder(.primary.opacity(0.16), lineWidth: 0.5) }
            } else {
                Image(systemName: "doc.text").foregroundStyle(.secondary)
            }
        }
        .frame(width: size.width, height: size.height)
        .accessibilityHidden(true)
        .task(priority: .utility) {
            let loaded = await CoverLoader.shared.image(for: source)
            if !Task.isCancelled { image = loaded }
        }
    }
}
