// The native shell: a small floating window that shows ui/index.html.
// The page draws the timer; this side moves the window and owns what has to
// happen on time even when the page is not being drawn: the chime and the
// dock badge.

import AppKit
import WebKit

let cardSize = NSSize(width: 220, height: 236) // matches .card in ui/style.css
let cardRadius: CGFloat = 22

final class CardWebView: WKWebView {
    private(set) var lastMouseDown: NSEvent?

    // A click on the timer acts at once, even when another app is in front
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        lastMouseDown = event
        super.mouseDown(with: event)
    }
}

final class CardWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, WKScriptMessageHandler, WKNavigationDelegate {
    private var window: CardWindow!
    private var webView: CardWebView!

    private var endDate: Date?
    private var finishTimer: Timer?
    private var badgeTimer: Timer?
    private var chime: Task<Void, Never>?
    private var activity: NSObjectProtocol?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.mainMenu = makeMenu()
        makeWindow()
        NSApp.activate()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    // MARK: Window

    private func makeWindow() {
        let frame = NSRect(origin: .zero, size: cardSize)

        let configuration = WKWebViewConfiguration()
        configuration.userContentController.add(self, name: "timer")
        webView = CardWebView(frame: frame, configuration: configuration)
        webView.autoresizingMask = [.width, .height]
        webView.navigationDelegate = self
        webView.setValue(false, forKey: "drawsBackground") // the page paints its own surface

        // The rounded layer gives the window its shape, and so its shadow
        let card = NSView(frame: frame)
        card.wantsLayer = true
        card.layer?.cornerRadius = cardRadius
        card.layer?.masksToBounds = true
        card.addSubview(webView)

        window = CardWindow(contentRect: frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = true
        window.level = .floating
        window.contentView = card
        if window.setFrameUsingName("Timer") {
            window.setContentSize(cardSize) // keep the remembered place, not an old size
        } else {
            window.center()
        }
        window.setFrameAutosaveName("Timer")

        let ui = Bundle.main.resourceURL!.appendingPathComponent("ui")
        webView.loadFileURL(ui.appendingPathComponent("index.html"), allowingReadAccessTo: ui)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(webView)
        window.invalidateShadow()
    }

    // MARK: Messages from the page

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let body = message.body as? [String: Any], let type = body["type"] as? String else { return }
        switch type {
        case "schedule":
            guard let endAt = body["endAt"] as? Double else { return }
            schedule(until: Date(timeIntervalSince1970: endAt / 1000))
        case "cancel":
            cancel()
        case "drag":
            if let event = webView.lastMouseDown, NSEvent.pressedMouseButtons & 1 == 1 {
                window.performDrag(with: event)
            }
        case "close":
            window.close()
        default:
            break
        }
    }

    // MARK: The running timer

    private func schedule(until end: Date) {
        cancel()
        endDate = end
        // Keeps App Nap from holding the timers back while it counts
        activity = ProcessInfo.processInfo.beginActivity(
            options: .userInitiatedAllowingIdleSystemSleep, reason: "Timer running")

        let finish = Timer(fire: end, interval: 0, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.finished() }
        }
        let badge = Timer(timeInterval: 0.25, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.updateBadge() }
        }
        RunLoop.main.add(finish, forMode: .common)
        RunLoop.main.add(badge, forMode: .common)
        finishTimer = finish
        badgeTimer = badge
        updateBadge()
    }

    private func cancel() {
        finishTimer?.invalidate()
        badgeTimer?.invalidate()
        chime?.cancel()
        endDate = nil
        updateBadge()
        if let activity { ProcessInfo.processInfo.endActivity(activity) }
        activity = nil
    }

    private func finished() {
        cancel()
        webView.evaluateJavaScript("window.thumper && window.thumper.sync()")
        window.orderFrontRegardless()
        NSApp.requestUserAttention(.informationalRequest)
        chime = Task {
            for _ in 0..<3 {
                let sound = NSSound(named: "Glass")
                sound?.stop()
                sound?.play()
                try? await Task.sleep(for: .seconds(1.8))
                if Task.isCancelled { return }
            }
        }
    }

    private func updateBadge() {
        var label: String?
        if let endDate {
            let total = max(0, Int(endDate.timeIntervalSinceNow.rounded(.up)))
            let (h, m, s) = (total / 3600, total % 3600 / 60, total % 60)
            label = h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
        }
        if NSApp.dockTile.badgeLabel != label { NSApp.dockTile.badgeLabel = label }
    }

    // MARK: Menu

    @objc private func closeWindow(_ sender: Any?) {
        window.close()
    }

    private func makeMenu() -> NSMenu {
        let name = ProcessInfo.processInfo.processName
        let bar = NSMenu()

        func submenu(_ title: String) -> NSMenu {
            let menu = NSMenu(title: title)
            let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            item.submenu = menu
            bar.addItem(item)
            return menu
        }

        let app = submenu(name)
        app.addItem(withTitle: "About \(name)", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        app.addItem(.separator())
        app.addItem(withTitle: "Hide \(name)", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        app.addItem(withTitle: "Quit \(name)", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")

        // Without these the task field has no cut, copy, paste or undo
        let edit = submenu("Edit")
        edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
        edit.addItem(.separator())
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")

        let windowMenu = submenu("Window")
        let close = windowMenu.addItem(withTitle: "Close", action: #selector(closeWindow(_:)), keyEquivalent: "w")
        close.target = self

        return bar
    }
}

MainActor.assumeIsolated {
    let delegate = AppDelegate()
    NSApplication.shared.delegate = delegate
    NSApplication.shared.setActivationPolicy(.regular)
    NSApplication.shared.run()
}
