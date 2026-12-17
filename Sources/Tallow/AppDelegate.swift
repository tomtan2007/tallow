import AppKit
import SwiftUI
import TallowCore

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate, NSPopoverDelegate {
    let model: AppModel
    let popover = NSPopover()
    private(set) var item: NSStatusItem!
    private(set) var floating: NSPanel?
    private let sounds = SoundPlayer()
    private var ticker: Timer?
    private var activity: NSObjectProtocol?
    private var outsideClicks: Any?

    init(defaults: UserDefaults = .standard) {
        model = AppModel(defaults: defaults)
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.button?.target = self
        item.button?.action = #selector(togglePanel)
        item.button?.imagePosition = .imageLeading
        item.button?.font = .monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)

        popover.behavior = .transient
        popover.appearance = NSAppearance(named: .aqua)
        popover.delegate = self
        let content = NSHostingController(rootView: PanelView(model: model, sounds: sounds))
        content.sizingOptions = .preferredContentSize
        popover.contentViewController = content

        model.onChange = { [weak self] in self?.refresh() }
        model.onFinish = { [weak self] in
            guard let self else { return }
            sounds.play(model.settings.sound, volume: model.settings.volume)
            // Not activating: someone may be typing in another app.
            openPanel(takingFocus: false)
        }
        refresh()
    }

    /// Opening the app again, from Finder or Spotlight, shows the panel.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        openPanel(takingFocus: true)
        return false
    }

    // MARK: Panel

    @objc func togglePanel() {
        if popover.isShown { popover.performClose(nil) } else { openPanel(takingFocus: true) }
    }

    private func openPanel(takingFocus: Bool) {
        guard let button = item.button else { return }
        if !popover.isShown {
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            whitenArrow()
        }
        if takingFocus {
            NSApp.activate()
            popover.contentViewController?.view.window?.makeKey()
        }
        if outsideClicks == nil {
            outsideClicks = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
                self?.popover.performClose(nil)
            }
        }
    }

    /// The panel's content stops short of the arrow, so the frame behind both is made white.
    private func whitenArrow() {
        guard let frame = popover.contentViewController?.view.window?.contentView?.superview,
              !frame.subviews.contains(where: { $0 is PaperView }) else { return }
        let paper = PaperView(frame: frame.bounds)
        paper.autoresizingMask = [.width, .height]
        frame.addSubview(paper, positioned: .below, relativeTo: nil)
    }

    func popoverDidClose(_ notification: Notification) {
        if let outsideClicks { NSEvent.removeMonitor(outsideClicks) }
        outsideClicks = nil
    }

    // MARK: Keeping up with the model

    private func refresh() {
        drawStatusItem()
        updateFloating()
        scheduleTick()
    }

    private func scheduleTick() {
        ticker?.invalidate()
        ticker = nil
        guard model.isRunning else {
            if let activity { ProcessInfo.processInfo.endActivity(activity) }
            activity = nil
            return
        }
        if activity == nil {
            // Without this, App Nap can delay the alarm. The Mac may still sleep.
            activity = ProcessInfo.processInfo.beginActivity(options: .userInitiatedAllowingIdleSystemSleep, reason: "Timer running")
        }
        // Wake just after the displayed second changes.
        let part = model.remaining.truncatingRemainder(dividingBy: 1)
        let timer = Timer(timeInterval: (part > 0.01 ? part : 1) + 0.005, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.model.tick()
                self.drawStatusItem()
                self.scheduleTick()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        ticker = timer
    }

    private func drawStatusItem() {
        guard let button = item.button else { return }
        let active = model.engine.isActive
        let left = active && model.engine.total > 0 ? model.remaining / model.engine.total : 0
        button.image = StatusIcon.image(left: left, lit: model.isRunning)
        let time = TimeText.format(model.remaining)
        button.title = active && model.settings.showsTimeInMenuBar ? " " + time : ""
        button.setAccessibilityLabel(active ? "Tallow, \(time) left\(model.isPaused ? ", paused" : "")" : "Tallow")
    }

    private func updateFloating() {
        guard model.settings.showsFloating else {
            floating?.orderOut(nil)
            return
        }
        if floating == nil {
            let panel = NSPanel(contentRect: NSRect(origin: .zero, size: FloatingView.size),
                                styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            panel.level = .floating
            panel.appearance = NSAppearance(named: .aqua)
            panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            panel.isMovableByWindowBackground = true
            panel.backgroundColor = .clear
            panel.isOpaque = false
            panel.hasShadow = true
            panel.hidesOnDeactivate = false
            panel.title = "Tallow floating display"
            panel.contentView = NSHostingView(rootView: FloatingView(model: model))
            if !panel.setFrameUsingName("floating"), let screen = NSScreen.main?.visibleFrame {
                panel.setFrameOrigin(NSPoint(x: screen.maxX - 152, y: screen.maxY - 74))
            }
            panel.setFrameAutosaveName("floating")
            floating = panel
        }
        if floating?.isVisible == false { floating?.orderFrontRegardless() }
    }
}

private final class PaperView: NSView {
    override func draw(_ dirtyRect: NSRect) {
        NSColor.white.setFill()
        bounds.fill()
    }
}

/// A pill that empties as the timer runs.
enum StatusIcon {
    static func image(left: Double, lit: Bool) -> NSImage {
        let image = NSImage(size: NSSize(width: 12, height: 18), flipped: false) { _ in
            NSColor.black.set()
            let outline = NSBezierPath(roundedRect: NSRect(x: 2.25, y: 2.25, width: 7.5, height: 13.5), xRadius: 3.75, yRadius: 3.75)
            outline.lineWidth = 1.5
            outline.stroke()
            NSBezierPath(roundedRect: NSRect(x: 4, y: 4, width: 4, height: 10), xRadius: 2, yRadius: 2).addClip()
            NSColor.black.withAlphaComponent(lit ? 1 : 0.55).set()
            NSBezierPath(rect: NSRect(x: 4, y: 4, width: 4, height: 10 * max(0, min(1, left)))).fill()
            return true
        }
        image.isTemplate = true
        return image
    }
}
