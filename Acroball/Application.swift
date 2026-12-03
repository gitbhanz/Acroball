import AppKit
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate, NSMenuItemValidation {
    private lazy var workspace = Workspace()
    private lazy var updates = AppUpdates(workspace: workspace)
    private var window: NSWindow?

    func applicationDidFinishLaunching(_ notification: Notification) {
        installMenus()
        showWindow()
        NSApp.activate(ignoringOtherApps: true)
        if let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String,
           let session = UpdateSession.take(from: UpdateSession.location, build: build) {
            workspace.restore(session)
        }
        DispatchQueue.main.async { self.updates.launch() }
    }

    private func showWindow() {
        if let window { window.makeKeyAndOrderFront(nil); return }
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1080, height: 740),
                         styleMask: [.titled, .closable, .miniaturizable, .resizable],
                         backing: .buffered, defer: false)
        window = w
        w.isReleasedWhenClosed = false
        w.tabbingMode = .disallowed
        w.minSize = NSSize(width: 550, height: 520)
        w.title = workspace.active?.id.lastPathComponent ?? "Acroball"
        w.delegate = self
        w.contentView = NSHostingView(rootView: ReaderWindow(workspace: workspace))
        w.titleVisibility = .hidden
        let name = NSTextField(labelWithString: w.title)
        name.font = .systemFont(ofSize: 13, weight: .medium)
        name.lineBreakMode = .byTruncatingMiddle
        name.alignment = .left
        let titleContainer = NSView(frame: NSRect(x: 0, y: 0, width: 285, height: 30))
        name.translatesAutoresizingMaskIntoConstraints = false
        titleContainer.addSubview(name)
        NSLayoutConstraint.activate([
            name.leadingAnchor.constraint(equalTo: titleContainer.leadingAnchor),
            name.trailingAnchor.constraint(equalTo: titleContainer.trailingAnchor),
            name.centerYAnchor.constraint(equalTo: titleContainer.centerYAnchor)
        ])
        let titleAccessory = NSTitlebarAccessoryViewController()
        titleAccessory.layoutAttribute = .left
        titleAccessory.view = titleContainer
        w.addTitlebarAccessoryViewController(titleAccessory)
        workspace.titleChanged = { [weak w] title in
            w?.title = title
            name.stringValue = title
            name.toolTip = title
        }

        let brand = NSStackView()
        brand.spacing = 3
        brand.edgeInsets = NSEdgeInsets(top: 2, left: 4, bottom: 2, right: 11)
        for (name, width, height) in [("Acrobat", 22, 22), ("Wordmark", 64, 16)] {
            let image = NSImageView(image: NSImage(named: name) ?? NSImage())
            image.contentTintColor = .labelColor
            image.imageScaling = .scaleProportionallyUpOrDown
            image.widthAnchor.constraint(equalToConstant: CGFloat(width)).isActive = true
            image.heightAnchor.constraint(equalToConstant: CGFloat(height)).isActive = true
            brand.addArrangedSubview(image)
        }
        brand.frame.size = brand.fittingSize
        brand.setAccessibilityElement(true)
        brand.setAccessibilityLabel("Acroball")
        let accessory = NSTitlebarAccessoryViewController()
        accessory.layoutAttribute = .right
        accessory.view = brand
        w.addTitlebarAccessoryViewController(accessory)
        w.center()
        w.setFrameAutosaveName("AcroballReaderWindow")
        w.makeKeyAndOrderFront(nil)
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        showWindow()
        workspace.enqueue(urls)
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showWindow()
        return true
    }

    func applicationWillTerminate(_ notification: Notification) { workspace.savePlace() }
    func windowWillClose(_ notification: Notification) { workspace.savePlace() }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    private func installMenus() {
        let main = NSMenu()
        NSApp.mainMenu = main
        func menu(_ title: String) -> NSMenu {
            let item = NSMenuItem()
            let submenu = NSMenu(title: title)
            item.submenu = submenu
            main.addItem(item)
            return submenu
        }
        func item(_ menu: NSMenu, _ title: String, _ action: Selector, _ key: String = "",
                  _ mods: NSEvent.ModifierFlags = .command, responder: Bool = false) {
            let item = menu.addItem(withTitle: title, action: action, keyEquivalent: key)
            item.keyEquivalentModifierMask = mods
            if !responder { item.target = self }
        }
        let app = menu("Acroball")
        item(app, "About Acroball", #selector(NSApplication.orderFrontStandardAboutPanel(_:)), responder: true)
        item(app, "Settings…", #selector(settings), ",")
        item(app, "Check for Updates…", #selector(checkForUpdates))
        app.addItem(.separator())
        item(app, "Hide Acroball", #selector(NSApplication.hide(_:)), "h", responder: true)
        item(app, "Quit Acroball", #selector(NSApplication.terminate(_:)), "q", responder: true)
        let file = menu("File")
        item(file, "Open PDFs…", #selector(openFiles), "o")
        item(file, "Close", #selector(closeTab), "w")
        let edit = menu("Edit")
        item(edit, "Cut", #selector(NSText.cut(_:)), "x", responder: true)
        item(edit, "Copy", #selector(NSText.copy(_:)), "c", responder: true)
        item(edit, "Paste", #selector(NSText.paste(_:)), "v", responder: true)
        item(edit, "Select All", #selector(NSText.selectAll(_:)), "a", responder: true)
        edit.addItem(.separator())
        item(edit, "Find…", #selector(findText), "f")
        item(edit, "Find Next", #selector(nextMatch), "g")
        item(edit, "Find Previous", #selector(previousMatch), "g", [.command, .shift])
        let view = menu("View")
        item(view, "Toggle Sidebar", #selector(toggleSidebar), "s", [.command, .control])
        item(view, "Page Thumbnails", #selector(thumbnails), "t", [.command, .option])
        view.addItem(.separator())
        item(view, "Fit One Page in Window", #selector(fitSingle), "1")
        item(view, "Fit Two Pages Side by Side in Window", #selector(fitSpread), "2")
        item(view, "Zoom In", #selector(zoomIn), "=")
        item(view, "Zoom Out", #selector(zoomOut), "-")
        let windowMenu = menu("Window")
        item(windowMenu, "Next Document", #selector(nextTab), "\t", .control)
        item(windowMenu, "Previous Document", #selector(previousTab), "\t", [.control, .shift])
        windowMenu.addItem(.separator())
        item(windowMenu, "Minimize", #selector(NSWindow.performMiniaturize(_:)), "m", responder: true)
        item(windowMenu, "Enter Full Screen", #selector(NSWindow.toggleFullScreen(_:)), "f", [.command, .control], responder: true)
        NSApp.windowsMenu = windowMenu
    }

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        switch item.action {
        case #selector(nextMatch), #selector(previousMatch): return workspace.search.count > 0
        case #selector(nextTab), #selector(previousTab): return workspace.tabs.count > 1
        case #selector(findText), #selector(thumbnails), #selector(fitSingle), #selector(fitSpread), #selector(zoomIn), #selector(zoomOut):
            return workspace.activeID != nil
        default: return true
        }
    }

    @objc private func openFiles() { showWindow(); workspace.chooseFiles() }
    @objc private func settings() { showWindow(); workspace.showsSettings = true }
    @objc private func checkForUpdates() { updates.checkManually() }
    @objc private func closeTab() {
        if let id = workspace.activeID { workspace.close(id) } else { window?.performClose(nil) }
    }
    @objc private func toggleSidebar() { workspace.showsSidebar.toggle() }
    @objc private func thumbnails() { workspace.showsSidebar = true; workspace.sidebarTab = .open; workspace.showsThumbnails.toggle() }
    @objc private func findText() { workspace.showFind() }
    @objc private func nextMatch() { workspace.search.move(by: 1) }
    @objc private func previousMatch() { workspace.search.move(by: -1) }
    @objc private func fitSingle() { workspace.fit(.single) }
    @objc private func fitSpread() { workspace.fit(.spread) }
    @objc private func zoomIn() { workspace.zoom(by: 1.2) }
    @objc private func zoomOut() { workspace.zoom(by: 1/1.2) }
    @objc private func nextTab() { workspace.cycle(by: 1) }
    @objc private func previousTab() { workspace.cycle(by: -1) }
}
