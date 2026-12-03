import PDFKit
import Combine

/// PDFKit searches incrementally. Only the selected match is painted by the viewer.
final class DocumentSearch: ReaderDocumentDelegate, ObservableObject {
    @Published var query = "" { didSet { if oldValue != query { schedule() } } }
    @Published private(set) var status = ""
    @Published private(set) var count = 0
    private var matches = [PDFSelection]()
    private var index = 0
    private weak var view: PDFView?
    private weak var document: PDFDocument?
    private var pending: DispatchWorkItem?
    private var runningQuery: String?

    func bind(_ view: PDFView) {
        pending?.cancel()
        document?.delegate = ReaderDocumentDelegate.drawingOnly
        document?.cancelFindString()
        runningQuery = nil
        self.view = view
        document = view.document
        document?.delegate = self
        query = ""
        resetResults()
    }

    func move(by step: Int) {
        guard !matches.isEmpty else { return }
        index = (index + step + matches.count) % matches.count
        reveal()
    }

    private func resetResults() {
        matches.removeAll()
        count = 0
        index = 0
        status = ""
        view?.clearSelection()
    }

    private func schedule() {
        pending?.cancel()
        runningQuery = nil
        document?.cancelFindString()
        resetResults()
        guard !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        status = "Searching…"
        let work = DispatchWorkItem { [weak self] in self?.begin() }
        pending = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.18, execute: work)
    }

    private func begin() {
        guard let document, !query.isEmpty else { return }
        if document.isFinding {
            let retry = DispatchWorkItem { [weak self] in self?.begin() }
            pending = retry
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05, execute: retry)
            return
        }
        runningQuery = query
        document.beginFindString(query, withOptions: .caseInsensitive)
    }

    func didMatchString(_ instance: PDFSelection) {
        guard runningQuery == query, instance.pages.first?.document === document else { return }
        matches.append(instance)
        if matches.count == 1 {
            count = 1
            reveal()
        }
    }

    func documentDidEndDocumentFind(_ notification: Notification) {
        guard runningQuery == query, notification.object as? PDFDocument === document else { return }
        count = matches.count
        status = count == 0 ? "No matches" : "\(index + 1) of \(count)"
    }

    private func reveal() {
        let selection = matches[index]
        view?.setCurrentSelection(selection, animate: false)
        view?.go(to: selection)
        status = "\(index + 1) of \(matches.count)"
    }
}
