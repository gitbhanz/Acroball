import SwiftUI
import PDFKit

struct ReaderWindow: View {
    @ObservedObject var workspace: Workspace
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme
    @State private var targeted = false

    var body: some View {
        HStack(spacing: 0) {
            Group {
                if workspace.showsSidebar {
                    Sidebar(workspace: workspace)
                } else {
                    DocumentRail(workspace: workspace)
                }
            }
            .frame(width: workspace.showsSidebar ? 230 : 54)
            .frame(maxHeight: .infinity)
            .clipped()
            .background(workspace.theme == .sepia ? Color(red: 0.93, green: 0.90, blue: 0.84) : (colorScheme == .dark ? Color(white: 0.115) : Color(white: 0.967)))
            .overlay(alignment: .trailing) { Divider() }
            ZStack(alignment: .topLeading) {
                PDFSurface(reader: workspace.canvas)
                if workspace.activeID == nil {
                    VStack(spacing: 17) {
                        Image("Acrobat").resizable().scaledToFit().frame(width: 82, height: 82)
                            .accessibilityHidden(true)
                        Text("Open a PDF").font(.system(size: 25, weight: .semibold)).tracking(-0.8)
                        Text("Drop files here to start reading.")
                            .foregroundStyle(.secondary).padding(.top, -10)
                        Button(action: workspace.chooseFiles) {
                            HStack(spacing: 16) {
                                Text("Choose files").fontWeight(.medium)
                                Text("⌘O").opacity(0.7).font(.caption)
                            }.padding(.horizontal, 12).frame(height: 30)
                        }
                        .buttonStyle(.plain)
                        .background(Color.primary, in: RoundedRectangle(cornerRadius: 6))
                        .foregroundStyle(colorScheme == .dark ? .black : .white)
                        .padding(.top, 2)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(colorScheme == .dark ? Color(white: 0.086) : Color(white: 0.99))
                }
                if workspace.opening {
                    ProgressView().controlSize(.small).padding(12)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: workspace.showsSidebar)
        .overlay {
            if targeted {
                RoundedRectangle(cornerRadius: 9).strokeBorder(.primary.opacity(0.5), style: StrokeStyle(lineWidth: 2, dash: [6, 4]))
                    .padding(6).allowsHitTesting(false)
            }
        }
        .dropDestination(for: URL.self) { urls, _ in
            let files = urls.filter { $0.isFileURL && $0.pathExtension.lowercased() == "pdf" }
            workspace.enqueue(files)
            return !files.isEmpty
        } isTargeted: { targeted = $0 }
        .sheet(isPresented: $workspace.showsSettings) { ReaderSettings(workspace: workspace) }
    }
}

private struct DocumentRail: View {
    @ObservedObject var workspace: Workspace

    var body: some View {
        VStack(spacing: 0) {
            IconButton("Show sidebar", symbol: "sidebar.left") { workspace.showsSidebar = true }
                .padding(.top, 13).padding(.bottom, 10)
            ScrollViewReader { scroll in
                ScrollView {
                    LazyVStack(spacing: 3) {
                        ForEach(workspace.tabs) { tab in
                            let selected = tab.id == workspace.activeID
                            Button { workspace.select(tab.id) } label: {
                                DocumentCover(source: .tab(tab), size: CGSize(width: 32, height: 40))
                                    .id(ObjectIdentifier(tab.cover))
                                    .frame(width: 42, height: 48).contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .background(.primary.opacity(selected ? 0.10 : 0), in: RoundedRectangle(cornerRadius: 6))
                            .overlay(alignment: .leading) {
                                if selected { Capsule().fill(.primary).frame(width: 2, height: 18).allowsHitTesting(false) }
                            }
                            .help(tab.id.path).accessibilityLabel(tab.id.lastPathComponent)
                            .accessibilityAddTraits(selected ? .isSelected : [])
                            .contextMenu { Button("Close document") { workspace.close(tab.id) } }
                            .id(tab.id)
                        }
                    }.padding(.bottom, 6)
                }
                .onChange(of: workspace.activeID, initial: true) { _, id in
                    if let id { scroll.scrollTo(id) }
                }
            }
            if let version = workspace.availableUpdate {
                IconButton("Update to " + version + " and restart", symbol: "arrow.down.circle") { workspace.installUpdate?() }
                    .padding(.bottom, 8)
            }
        }
    }
}

struct IconButton: View {
    let label: String
    let symbol: String
    var action: () -> Void
    @State private var hover = false

    init(_ label: String, symbol: String, action: @escaping () -> Void) {
        self.label = label
        self.symbol = symbol
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 13, weight: .medium))
                .frame(width: 27, height: 26).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .background(.primary.opacity(hover ? 0.08 : 0), in: RoundedRectangle(cornerRadius: 5))
        .onHover { hover = $0 }
        .help(label).accessibilityLabel(label)
    }
}

struct Sidebar: View {
    @ObservedObject var workspace: Workspace
    @Environment(\.colorScheme) private var colorScheme
    @State private var editingPage = false
    @State private var pageEntry = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Documents").font(.system(size: 14, weight: .semibold))
                Spacer()
                IconButton("Open PDFs", symbol: "plus", action: workspace.chooseFiles)
                IconButton("Hide sidebar", symbol: "sidebar.left") { workspace.showsSidebar = false }
            }.padding(.horizontal, 13).padding(.top, 13).padding(.bottom, 10)
            Picker("Documents", selection: $workspace.sidebarTab) {
                Text("Open").tag(Workspace.SidebarTab.open)
                Text("Recent").tag(Workspace.SidebarTab.recent)
            }
            .pickerStyle(.segmented).labelsHidden()
            .padding(.horizontal, 12).padding(.bottom, 9)
            if workspace.sidebarTab == .recent {
                RecentList(history: workspace.recent, open: workspace.openRecent, clear: workspace.clearRecentHistory)
            } else if workspace.tabs.isEmpty {
                Text("No open documents").foregroundStyle(.secondary)
                    .font(.system(size: 12)).padding(.horizontal, 16).padding(.top, 6)
                Spacer()
            } else {
                ScrollView {
                    LazyVStack(spacing: 2) {
                        ForEach(workspace.tabs) { tab in
                            DocumentRow(tab: tab, selected: tab.id == workspace.activeID,
                                        select: { workspace.select(tab.id) }, close: { workspace.close(tab.id) })
                        }
                    }.padding(.horizontal, 8)
                }
                .frame(maxHeight: workspace.showsThumbnails ? 132 : .infinity)
                if workspace.showsSearch {
                    SearchPanel(search: workspace.search) { workspace.search.query = ""; workspace.showsSearch = false }
                        .padding(.horizontal, 12).padding(.vertical, 5)
                }
                if workspace.showsThumbnails {
                    Divider()
                    ThumbnailStrip(workspace: workspace).frame(minHeight: 52, maxHeight: .infinity)
                }
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("Page \(workspace.pageNumber) of \(workspace.pageCount)")
                            .font(.system(size: 12, weight: .medium)).monospacedDigit()
                        Spacer()
                        IconButton("Previous page", symbol: "chevron.up") { workspace.go(to: workspace.pageNumber - (workspace.layout == .spread ? 2 : 1)) }
                            .disabled(workspace.pageNumber <= 1)
                        IconButton("Next page", symbol: "chevron.down") { workspace.go(to: min(workspace.pageCount, workspace.pageNumber + (workspace.layout == .spread ? 2 : 1))) }
                            .disabled(workspace.pageNumber >= workspace.pageCount || (workspace.layout == .spread && workspace.pageNumber + 1 == workspace.pageCount))
                    }
                    HStack(spacing: 2) {
                        IconButton("Find in PDF", symbol: "magnifyingglass", action: workspace.showFind)
                        IconButton("Toggle page thumbnails", symbol: "square.grid.2x2") { workspace.showsThumbnails.toggle() }
                            .background(workspace.showsThumbnails ? Color.primary.opacity(0.08) : .clear, in: RoundedRectangle(cornerRadius: 4))
                        IconButton("Go to page", symbol: "number") { pageEntry = ""; editingPage = true }
                            .popover(isPresented: $editingPage) {
                                TextField("Page number", text: $pageEntry).textFieldStyle(.roundedBorder)
                                    .frame(width: 110).padding(10)
                                    .onSubmit {
                                        if let n = Int(pageEntry), (1...max(1, workspace.pageCount)).contains(n) {
                                            workspace.go(to: n); editingPage = false
                                        } else { NSSound.beep() }
                                    }
                            }
                        Spacer()
                        IconButton("Zoom out", symbol: "minus") { workspace.zoom(by: 1 / 1.2) }
                        Text("\(workspace.zoomPercent)%").monospacedDigit().font(.caption)
                        IconButton("Zoom in", symbol: "plus") { workspace.zoom(by: 1.2) }
                    }
                    Divider().padding(.vertical, 6)
                    Text("Page layout").font(.caption.weight(.semibold)).foregroundStyle(.secondary).padding(.bottom, 2)
                    layoutButton("Fit one page", symbol: "rectangle.portrait", mode: .single)
                    layoutButton("Fit two pages side by side", symbol: "book.pages", mode: .spread)
                }.padding(.horizontal, 14).padding(.bottom, 12)
            }
            Divider()
            if let version = workspace.availableUpdate {
                Button { workspace.installUpdate?() } label: {
                    Label("Update and Restart", systemImage: "arrow.down.circle")
                }
                .buttonStyle(.plain).font(.system(size: 12, weight: .medium))
                .help("Update to " + version + " and reopen your documents")
                .padding(.horizontal, 14).padding(.top, 10)
            }
            HStack(spacing: 4) {
                Menu {
                    ForEach(ReaderAppearance.allCases) { mode in
                        Button { workspace.theme = mode } label: {
                            if workspace.theme == mode { Label(mode.label, systemImage: "checkmark") }
                            else { Text(mode.label) }
                        }
                    }
                } label: {
                    Label(workspace.theme.label, systemImage: workspace.theme == .sepia ? "book.closed" : (colorScheme == .dark ? "moon" : "sun.max"))
                        .font(.system(size: 12))
                }
                .menuStyle(.borderlessButton).fixedSize().accessibilityLabel("Appearance").accessibilityValue(workspace.theme.label)
                Spacer()
                IconButton("Settings", symbol: "gearshape") { workspace.showsSettings = true }
            }.foregroundStyle(.secondary).padding(.horizontal, 11).frame(height: 42)
        }
    }

    private func layoutButton(_ title: String, symbol: String, mode: PageLayout) -> some View {
        Button { workspace.fit(mode) } label: {
            HStack(spacing: 5) {
                Image(systemName: symbol).frame(width: 16)
                Text(title).fixedSize(horizontal: true, vertical: false)
                Spacer(minLength: 0)
                if workspace.isFitted && workspace.layout == mode { Image(systemName: "checkmark").font(.caption.bold()) }
            }.font(.system(size: 12)).padding(.horizontal, 7).frame(height: 27).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .background(workspace.isFitted && workspace.layout == mode ? Color.primary.opacity(0.065) : .clear, in: RoundedRectangle(cornerRadius: 5))
        .help(title + " in window")
        .accessibilityAddTraits(workspace.isFitted && workspace.layout == mode ? .isSelected : [])
    }
}

private struct RecentList: View {
    @ObservedObject var history: RecentHistory
    let open: (URL) -> Void
    let clear: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if history.items.isEmpty {
                Text("No recent PDFs").font(.system(size: 12)).foregroundStyle(.secondary)
                    .padding(.leading, 16).padding(.top, 6)
                Spacer()
            } else {
                ScrollView {
                    LazyVStack(spacing: 2) {
                        ForEach(history.items) { file in
                            Button { open(file.id) } label: {
                                HStack(spacing: 8) {
                                    DocumentCover(source: .recent(file), size: CGSize(width: 23, height: 29))
                                        .id(file.opened)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(file.url.lastPathComponent).lineLimit(1).truncationMode(.middle)
                                        Text(file.url.deletingLastPathComponent().lastPathComponent)
                                            .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                                    }
                                    Spacer(minLength: 0)
                                }.font(.system(size: 12)).padding(.horizontal, 8)
                                    .frame(maxWidth: .infinity, minHeight: 38, alignment: .leading).contentShape(Rectangle())
                            }
                            .buttonStyle(.plain).help(file.url.path)
                            .accessibilityHint("Reopen this PDF")
                        }
                    }.padding(.horizontal, 8)
                }
            }
            if let issue = history.storageIssue {
                Text(issue).font(.caption).foregroundStyle(.secondary).padding(.horizontal, 14)
            }
            HStack {
                Text("Last 30 days").font(.caption).foregroundStyle(.secondary)
                Spacer()
                IconButton("Clear recent history", symbol: "trash", action: clear)
                    .disabled(history.items.isEmpty && history.storageIssue == nil)
            }.padding(.horizontal, 13).padding(.vertical, 5)
        }
        .onAppear { history.prune() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in history.prune() }
    }
}

private struct DocumentRow: View {
    let tab: ReaderTab
    let selected: Bool
    let select: () -> Void
    let close: () -> Void
    @State private var hover = false

    var body: some View {
        HStack(spacing: 0) {
            Button(action: select) {
                HStack(spacing: 8) {
                    DocumentCover(source: .tab(tab), size: CGSize(width: 23, height: 29))
                        .id(ObjectIdentifier(tab.cover))
                    Text(tab.name).fontWeight(selected ? .medium : .regular).lineLimit(1).truncationMode(.middle)
                    Spacer(minLength: 0)
                }.frame(maxHeight: .infinity).contentShape(Rectangle())
            }
            .buttonStyle(.plain).help(tab.id.path)
            .accessibilityLabel(tab.id.lastPathComponent)
            .accessibilityAddTraits(selected ? .isSelected : [])
            if selected || hover { IconButton("Close " + tab.name, symbol: "xmark", action: close) }
        }
        .font(.system(size: 12)).padding(.leading, 10).padding(.trailing, 2).frame(height: 33)
        .background(.primary.opacity(selected ? 0.085 : (hover ? 0.04 : 0)), in: RoundedRectangle(cornerRadius: 6))
        .onHover { hover = $0 }
        .contextMenu { Button("Close document", action: close) }
    }
}

private struct SearchPanel: View {
    @ObservedObject var search: DocumentSearch
    let close: () -> Void
    @FocusState private var focus: Bool
    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 3) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Find in PDF", text: $search.query).textFieldStyle(.plain).focused($focus)
                    .onSubmit { search.move(by: 1) }
                IconButton("Close search", symbol: "xmark", action: close)
            }.padding(.leading, 7).background(.background, in: RoundedRectangle(cornerRadius: 5))
            if !search.query.isEmpty {
                HStack {
                    Text(search.status).font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    IconButton("Previous match", symbol: "chevron.up") { search.move(by: -1) }
                    IconButton("Next match", symbol: "chevron.down") { search.move(by: 1) }
                }.disabled(search.count == 0)
            }
        }
        .onAppear { focus = true }
        .onReceive(NotificationCenter.default.publisher(for: .focusReaderSearch)) { _ in focus = true }
        .onExitCommand(perform: close)
    }
}

private struct ReaderSettings: View {
    @ObservedObject var workspace: Workspace
    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text("Settings").font(.title2.weight(.semibold))
            Picker("Appearance", selection: $workspace.theme) {
                ForEach(ReaderAppearance.allCases) { mode in Text(mode.label).tag(mode) }
            }.pickerStyle(.segmented)
            Divider()
            VStack(alignment: .leading, spacing: 12) {
                Text(workspace.active?.id.lastPathComponent ?? "Document display").font(.headline).lineLimit(1).truncationMode(.middle)
                if workspace.activeID != nil {
                    adjustment("Brightness", key: \.brightness, range: -25...25)
                    adjustment("Contrast", key: \.contrast, range: 65...135)
                    Toggle("Use original page colors", isOn: Binding(
                        get: { workspace.fileDisplay.originalColors },
                        set: { var v = workspace.fileDisplay; v.originalColors = $0; workspace.adjust(v) }
                    ))
                    HStack {
                        Text("Saved for this PDF.").font(.caption).foregroundStyle(.secondary)
                        Spacer()
                        Button("Reset adjustments") { workspace.adjust(FileDisplay()) }
                            .disabled(workspace.fileDisplay == FileDisplay())
                    }
                } else {
                    Text("Open a PDF to adjust its brightness and contrast.").foregroundStyle(.secondary)
                }
            }
            Divider()
            Toggle("Remember reading position", isOn: $workspace.remembersPlace)
            HStack { Spacer(); Button("Done") { workspace.showsSettings = false }.keyboardShortcut(.defaultAction) }
        }.padding(24).frame(width: 410)
    }

    private func adjustment(_ label: String, key: WritableKeyPath<FileDisplay, Int>, range: ClosedRange<Double>) -> some View {
        HStack {
            Text(label).frame(width: 70, alignment: .leading)
            Slider(value: Binding(
                get: { Double(workspace.fileDisplay[keyPath: key]) },
                set: { var v = workspace.fileDisplay; v[keyPath: key] = Int($0.rounded()); workspace.adjust(v) }
            ), in: range, step: 1) { Text(label) }
                .labelsHidden().accessibilityLabel(label)
            Text("\(workspace.fileDisplay[keyPath: key])%").monospacedDigit().frame(width: 42, alignment: .trailing)
        }
    }
}
