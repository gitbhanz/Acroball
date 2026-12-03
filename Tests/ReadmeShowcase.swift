import AppKit
import PDFKit
import SwiftUI
import ScreenCaptureKit

// Documentation-only entry point. Build with the app sources instead of Main.swift.
@main
struct ReadmeShowcase {
    static let paper = CGSize(width: 480, height: 680)
    static let ink = NSColor(srgbRed: 0.13, green: 0.18, blue: 0.17, alpha: 1)
    static let accent = NSColor(srgbRed: 0.65, green: 0.30, blue: 0.20, alpha: 1)

    static func text(_ value: String, x: CGFloat, y: CGFloat, width: CGFloat,
                     size: CGFloat, serif: Bool = false, color: NSColor = ink) {
        let style = NSMutableParagraphStyle()
        style.lineSpacing = size * 0.30
        let font = serif ? (NSFont(name: "Georgia", size: size) ?? NSFont.systemFont(ofSize: size))
                         : NSFont.systemFont(ofSize: size)
        NSAttributedString(string: value, attributes: [.font: font, .foregroundColor: color, .paragraphStyle: style])
            .draw(with: CGRect(x: x, y: y, width: width, height: 550), options: [.usesLineFragmentOrigin])
    }

    static func makePDF(_ url: URL, title: String, pages: Int, plain: Bool = false) throws {
        var box = CGRect(origin: .zero, size: paper)
        guard let context = CGContext(url as CFURL, mediaBox: &box, nil) else { throw Failure("Cannot create sample PDF") }
        for page in 0..<pages {
            context.beginPDFPage(nil)
            context.saveGState()
            context.translateBy(x: 0, y: paper.height)
            context.scaleBy(x: 1, y: -1)
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: true)
            NSColor.white.setFill()
            context.fill(CGRect(origin: .zero, size: paper))
            if page == 0 && !plain {
                text("F I E L D   N O T E S     /     V O L .  0 1", x: 42, y: 36, width: 400, size: 9, color: accent)
                text(title, x: 40, y: 96, width: 400, size: 43, serif: true)
                text("Small observations for curious minds.", x: 43, y: 240, width: 395, size: 13)
                context.setFillColor(NSColor(srgbRed: 0.89, green: 0.76, blue: 0.57, alpha: 1).cgColor)
                context.fillEllipse(in: CGRect(x: 274, y: 332, width: 100, height: 100))
                context.setFillColor(NSColor(srgbRed: 0.32, green: 0.47, blue: 0.40, alpha: 1).cgColor)
                context.move(to: CGPoint(x: 42, y: 512)); context.addLine(to: CGPoint(x: 173, y: 354))
                context.addLine(to: CGPoint(x: 326, y: 512)); context.closePath(); context.fillPath()
                context.setFillColor(ink.cgColor)
                context.move(to: CGPoint(x: 163, y: 512)); context.addLine(to: CGPoint(x: 318, y: 413))
                context.addLine(to: CGPoint(x: 438, y: 512)); context.closePath(); context.fillPath()
                text("A C R O B A L L   S A M P L E   L I B R A R Y", x: 43, y: 601, width: 390, size: 9)
            } else {
                text("F I E L D   N O T E S     /     O N   A T T E N T I O N", x: 42, y: 34, width: 400, size: 9, color: accent)
                let heading = page % 2 == 1 ? "Make room for\na good idea." : "A little less hurry.\nA little more wonder."
                text(heading, x: 40, y: 80, width: 400, size: 34, serif: true)
                let paragraphs = page % 2 == 1
                    ? ["A page is a small invitation to slow down. You do not need to finish the book today. You only need enough space to meet the idea in front of you.",
                       "Find a comfortable place. Let the light settle. Read a paragraph twice if it deserves a second visit. Some ideas arrive quietly and stay for a long time.",
                       "There is a useful kind of attention that asks for very little: a clear page, a thought worth following, and the freedom to pause.",
                       "When it is time to leave, keep your place. A good reading habit is less about reaching the end and more about wanting to return."]
                    : ["Notice what holds your attention without asking for it. A line of type. The edge of a leaf. The way a familiar sentence changes when you read it again.",
                       "Curiosity rarely needs a complicated plan. Follow one question into another. Keep the useful parts close, and let the rest wait.",
                       "Leave a little room between one thing and the next. That small pause is often where understanding begins."]
                var y: CGFloat = 204
                for paragraph in paragraphs {
                    text(paragraph, x: 43, y: y, width: 394, size: 14, serif: true)
                    y += 95
                }
                if page % 2 == 0 {
                    context.setStrokeColor(accent.cgColor); context.setLineWidth(1.2)
                    context.move(to: CGPoint(x: 43, y: 525)); context.addLine(to: CGPoint(x: 437, y: 525)); context.strokePath()
                    text("Notice.   Read.   Reflect.   Return.", x: 43, y: 542, width: 390, size: 15, serif: true, color: accent)
                }
                text("ACROBALL  /  ORIGINAL DEMONSTRATION TEXT", x: 43, y: 630, width: 340, size: 8)
                text(String(page + 1), x: 420, y: 627, width: 25, size: 10)
            }
            NSGraphicsContext.restoreGraphicsState()
            context.restoreGState()
            context.endPDFPage()
        }
        context.closePDF()
    }

    struct Failure: Error { let message: String; init(_ message: String) { self.message = message } }
    @MainActor static func settle(_ seconds: Double = 0.6) async {
        try? await Task.sleep(for: .seconds(seconds))
    }

    @MainActor static func capture(_ window: NSWindow, to url: URL) async throws {
        await settle(1)
        let windows = try await SCShareableContent.currentProcess.windows
        guard let own = windows.first(where: { $0.windowID == CGWindowID(window.windowNumber) }) else {
            throw Failure("Showcase window unavailable")
        }
        let config = SCStreamConfiguration()
        config.width = Int(own.frame.width * 2)
        config.height = Int(own.frame.height * 2)
        config.showsCursor = false
        config.ignoreShadowsSingleWindow = true
        config.colorSpaceName = CGColorSpace.sRGB
        let shot = try await SCScreenshotManager.captureImage(
            contentFilter: SCContentFilter(desktopIndependentWindow: own), configuration: config)
        guard let data = NSBitmapImageRep(cgImage: shot).representation(using: .png, properties: [:]) else {
            throw Failure("Screenshot encoding failed")
        }
        try data.write(to: url)
        print("Captured", url.lastPathComponent)
    }

    @MainActor static func main() throws {
        setbuf(stdout, nil)
        let root = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        let assets = URL(fileURLWithPath: CommandLine.arguments[2], isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: assets, withIntermediateDirectories: true)
        let books = ["A Slower Kind of Reading", "Notes on Attention", "The Shape of a Good Day"]
        let titles = ["A slower kind\nof reading.", "Notes on\nattention.", "The shape of\na good day."]
        let urls = books.map { root.appendingPathComponent($0 + ".pdf") }
        for (index, url) in urls.enumerated() { try makePDF(url, title: titles[index], pages: 12) }
        try makePDF(root.appendingPathComponent("250-page reading sample.pdf"), title: "Reading sample", pages: 250, plain: true)
        if CommandLine.arguments.contains("--fixtures-only") { return }
        let domain = Bundle.main.bundleIdentifier!
        UserDefaults.standard.removePersistentDomain(forName: domain)
        let app = NSApplication.shared
        let isolatedWorkspace = Workspace(defaults: .standard, historyFile: root.appendingPathComponent("showcase-history.plist"))
        let delegate = AppDelegate(workspace: isolatedWorkspace)
        app.setActivationPolicy(.regular)
        app.delegate = delegate
        Task { @MainActor in
            do {
                await settle()
                guard let window = app.windows.first(where: { $0.contentView is NSHostingView<ReaderWindow> }),
                      let content = window.contentView as? NSHostingView<ReaderWindow> else { throw Failure("Reader did not launch") }
                let model = content.rootView.workspace
                model.clearRecentHistory()
                window.setContentSize(NSSize(width: 1220, height: 800)); window.center()
                model.enqueue(urls)
                while model.opening { await settle(0.1) }
                model.select(urls[0]); model.theme = .light; model.fit(.spread); model.go(to: 3)
                await settle()
                try await capture(window, to: assets.appendingPathComponent("reading-light.png"))
                model.theme = .dark
                try await capture(window, to: assets.appendingPathComponent("reading-dark.png"))
                model.theme = .sepia; model.showsSidebar = false
                try await capture(window, to: assets.appendingPathComponent("reading-sepia.png"))
                model.clearRecentHistory()
                model.remembersPlace = false
                for url in urls { model.close(url) }
                UserDefaults.standard.removePersistentDomain(forName: domain)
                app.terminate(nil)
            } catch {
                print("Showcase failed:", error)
                exit(1)
            }
        }
        withExtendedLifetime(delegate) { app.run() }
    }
}
