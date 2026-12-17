#if DEBUG
import AppKit
import TallowCore

/// Drives the real app with mouse and key events: `Tallow --self-check <folder for images>`.
@MainActor enum SelfCheck {
    private static let suite = "tallow-self-check"
    private static var failures = 0

    static func defaults() -> UserDefaults {
        let d = UserDefaults(suiteName: suite)!
        d.removePersistentDomain(forName: suite)
        return d
    }

    static func run(_ app: AppDelegate, saving folder: URL) {
        Task { @MainActor in
            await wait(1)
            let m = app.model
            m.settings.volume = 0
            app.togglePanel()
            await wait(1)
            guard let w = app.popover.contentViewController?.view.window else { print("FAIL no panel"); exit(1) }
            check("panel opens from the menu bar", app.popover.isShown)
            shoot(w, "live-idle", folder)

            mouse(w, .leftMouseDown, 80, 104); mouse(w, .leftMouseDragged, 150, 104); mouse(w, .leftMouseDragged, 216, 104); mouse(w, .leftMouseUp, 216, 104)
            await wait(0.3)
            check("dragging the bar sets 45 minutes (got \(m.draft / 60))", m.draft == 2700)

            await click(w, 260, 42)
            check("Start starts 45 minutes", m.isRunning && m.remaining > 2690)
            await wait(0.4)
            check("menu bar shows the time (\(app.item.button?.title ?? ""))", app.item.button?.title.hasPrefix(" 4") == true)
            shoot(w, "live-running", folder)
            key(w, " ", 49); await wait(0.3)
            check("Space pauses", m.isPaused)
            key(w, " ", 49); await wait(0.3)
            check("Space resumes", m.isRunning)
            let before = m.remaining
            await click(w, 40, 135)
            check("Add 5 minutes", m.remaining > before + 290)
            await click(w, 264, 135)
            check("Cancel", m.engine.state == .idle && app.item.button?.title == "")

            await enter(w, "nope")
            check("a bad time is refused", !m.engine.isActive && m.draft == 2700)
            shoot(w, "live-rejected", folder)
            await enter(w, "4s")
            check("typing 4s and Return starts it (got \(m.draft)s)", m.isRunning && m.draft == 4)

            app.popover.performClose(nil)
            NSApp.hide(nil)
            await wait(1.5)
            check("panel closes", !app.popover.isShown)
            let active = NSApp.isActive
            await wait(4)
            check("panel opens itself at zero", app.popover.isShown && m.isFinished)
            check("without taking focus (active before: \(active), after: \(NSApp.isActive))", !NSApp.isActive)
            if let w = app.popover.contentViewController?.view.window { shoot(w, "live-finished", folder) }

            m.settings.showsFloating = true
            m.start(minutes: 25)
            await wait(0.5)
            check("floating display shows above other windows", app.floating?.isVisible == true && app.floating?.level == .floating)
            if let f = app.floating { shoot(f, "live-floating", folder) }
            m.settings.showsFloating = false
            check("floating display hides", app.floating?.isVisible == false)

            for s in AlarmSound.allCases where s != .none {
                let url = Bundle.main.url(forResource: s.rawValue, withExtension: "wav")
                check("\(s.rawValue) sound loads", url.flatMap { NSSound(contentsOf: $0, byReference: false) } != nil)
            }
            UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite)
            print(failures == 0 ? "ALL PASSED" : "\(failures) FAILED")
            exit(failures == 0 ? 0 : 1)
        }
    }

    private static func check(_ name: String, _ ok: Bool) {
        print(ok ? "ok  " : "FAIL", name)
        if !ok { failures += 1 }
    }

    private static func wait(_ seconds: Double) async { try? await Task.sleep(for: .seconds(seconds)) }

    /// x and y are measured from the panel's top left.
    private static func mouse(_ w: NSWindow, _ type: NSEvent.EventType, _ x: CGFloat, _ y: CGFloat) {
        guard let view = NSApp.windows.first(where: { $0 === w })?.contentView.flatMap({ find($0) }) else { return }
        let local = NSPoint(x: x, y: view.isFlipped ? y : view.bounds.height - y)
        if let e = NSEvent.mouseEvent(with: type, location: view.convert(local, to: nil), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                      windowNumber: w.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: type == .leftMouseUp ? 0 : 1) {
            w.sendEvent(e)
        }
    }

    /// The panel's own content, inside the popover frame.
    private static func find(_ v: NSView) -> NSView? {
        if String(describing: type(of: v)).contains("NSHostingView") { return v }
        return v.subviews.lazy.compactMap(find).first
    }

    private static func click(_ w: NSWindow, _ x: CGFloat, _ y: CGFloat) async {
        mouse(w, .leftMouseDown, x, y); await wait(0.05); mouse(w, .leftMouseUp, x, y); await wait(0.3)
    }

    private static func key(_ w: NSWindow, _ chars: String, _ code: UInt16) {
        for type in [NSEvent.EventType.keyDown, .keyUp] {
            if let e = NSEvent.keyEvent(with: type, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                        windowNumber: w.windowNumber, context: nil, characters: chars, charactersIgnoringModifiers: chars, isARepeat: false, keyCode: code) {
                if type == .keyDown, w.performKeyEquivalent(with: e) { continue }
                w.sendEvent(e)
            }
        }
    }

    private static func enter(_ w: NSWindow, _ text: String) async {
        await click(w, 60, 41)
        (w.firstResponder as? NSTextView)?.selectAll(nil)
        (w.firstResponder as? NSTextView)?.insertText(text, replacementRange: NSRange(location: NSNotFound, length: 0))
        await wait(0.2)
        key(w, "\r", 36)
        await wait(0.4)
    }

    private static func shoot(_ w: NSWindow, _ name: String, _ folder: URL) {
        // A true capture of this window alone, if the system allows it.
        let file = folder.appendingPathComponent("\(name).png")
        try? FileManager.default.removeItem(at: file)
        guard CommandLine.arguments.contains("--screen") else { return draw(w, to: file) }
        let capture = Process()
        capture.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        capture.arguments = ["-x", "-o", "-l\(w.windowNumber)", file.path]
        try? capture.run()
        capture.waitUntilExit()
        if FileManager.default.fileExists(atPath: file.path) { return print("     captured \(name) from the screen") }
        draw(w, to: file)
    }

    private static func draw(_ w: NSWindow, to file: URL) {
        guard let v = w.contentView?.superview ?? w.contentView, let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) else { return }
        v.cacheDisplay(in: v.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: file)
    }
}
#endif
