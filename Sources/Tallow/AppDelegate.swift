import AppKit
import SwiftUI
import TallowCore

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate, NSPopoverDelegate, NSWindowDelegate {
    let model: AppModel
    let popover = NSPopover()
    private(set) var item: NSStatusItem!
    private(set) var floating: NSPanel?
    private(set) var dashboard: NSWindow?
    private(set) var welcome: NSWindow?
    /// Nil when this build has no server. Then there is nothing to sign in to, and the timer simply works.
    let account: Account?
    let updater: Updater
    /// Turned off by the self-check, which must not contact GitHub.
    var looksForUpdates = true
    private let webSignIn = WebSignIn()
    private let notifier = Notifier()
    private var watching: Timer?
    private var watchActivity: NSObjectProtocol?
    /// Replaced by the self-check, which must not ask for permission or show banners.
    lazy var allowNotifications: () async -> Bool = { [notifier] in await notifier.allow() }
    lazy var post: (String, String, UUID) -> Void = { [notifier] in notifier.post($0, $1, about: $2) }
    private var sharing: Timer?
    private var pendingShare: Task<Void, Never>?
    private let sounds = SoundPlayer()
    private var ticker: Timer?
    private var activity: NSObjectProtocol?
    private var outsideClicks: Any?
    /// Until then, clicks elsewhere don't close a panel that opened by itself.
    private var staysOpenUntil = Date.distantPast
    private var minutes: Timer?
    private(set) var lastClose = "never closed"
    /// Set by the self-check, so clicks made elsewhere during a run don't close the panel.
    var ignoresOutsideClicks = false

    static var studyFile: URL {
        URL.applicationSupportDirectory.appending(path: "Tallow/study.json")
    }

    static var server: Server? {
        func setting(_ key: String) -> String? { Bundle.main.object(forInfoDictionaryKey: key) as? String }
        return Server(url: setting("TallowServerURL"), key: setting("TallowServerKey"))
    }

    init(defaults: UserDefaults = .standard, studyFile: URL = AppDelegate.studyFile, server: Server? = AppDelegate.server,
         vault: SessionVault = SessionVault(load: { Keychain.load() }, save: { Keychain.save($0) })) {
        account = server.map { Account(server: $0, vault: vault, defaults: defaults) }
        model = AppModel(defaults: defaults, study: StudyStore(url: studyFile))
        updater = Updater(defaults: defaults)
    }

    /// Started by "Open at login", when nobody asked to see it.
    private static var startedAtLogin: Bool {
        guard let event = NSAppleEventManager.shared().currentAppleEvent, event.eventID == kAEOpenApplication else { return false }
        return event.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue == keyAELaunchedAsLogInItem
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let quietly = Self.startedAtLogin
        NSApp.mainMenu = MainMenu.make()
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.button?.target = self
        item.button?.action = #selector(togglePanel)
        item.button?.imagePosition = .imageLeading
        item.button?.font = .monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)

        popover.behavior = .transient
        popover.appearance = NSAppearance(named: .aqua)
        popover.delegate = self
        let content = NSHostingController(rootView: PanelView(model: model, sounds: sounds) { [weak self] in self?.openDashboard() }.environment(updater))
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
        if let account {
            notifier.onOpen = { [weak self] in self?.openDashboard(.friends) }
            account.onFriendChange = { [weak self] friend, started in self?.tell(friend, started) }
            let watch = Timer(timeInterval: 60, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.checkFriends() }
            }
            watch.tolerance = 10
            RunLoop.main.add(watch, forMode: .common)
            watching = watch
            watchSignIn(account)
            account.onNewProfile = { [weak self] in self?.shareSoon() }
            Task { await account.load(); await account.share(model) }
            // Keeps today's total fresh for friends, and catches anything missed while offline.
            let timer = Timer(timeInterval: 300, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.shareSoon(checkingIn: true) }
            }
            timer.tolerance = 30
            RunLoop.main.add(timer, forMode: .common)
            sharing = timer
        }
        if looksForUpdates { updater.start() }
        // Or the welcome window, when there is no one signed in.
        if !quietly { openDashboard() }
    }

    // MARK: Signing in

    /// Signing in comes first, but never interrupts a timer. Someone signed in earlier can work offline.
    private var isLocked: Bool {
        guard let account, model.engine.state == .idle else { return false }
        return switch account.stage {
        case .signedOut, .signingIn, .needsProfile: true
        case .loading, .ready: false
        }
    }

    /// Swaps the app for the welcome window, unless someone is working in another app.
    private func lock() {
        guard isLocked, NSApp.isActive, welcome?.isVisible != true || dashboard?.isVisible == true else { return }
        openWelcome()
    }

    private func watchSignIn(_ account: Account) {
        withObservationTracking { _ = account.stage } onChange: { [weak self] in
            Task { @MainActor in
                self?.lock()
                self?.watchSignIn(account)
            }
        }
    }

    func applicationDidBecomeActive(_ notification: Notification) { lock() }

    func openWelcome() {
        guard let account else { return }
        popover.performClose(nil)
        if welcome?.isVisible != true {
            let window = NSWindow(contentRect: NSRect(origin: .zero, size: WelcomeView.size),
                                  styleMask: [.titled, .closable, .miniaturizable, .fullSizeContentView], backing: .buffered, defer: false)
            window.title = "Welcome to Tallow"
            window.titleVisibility = .hidden
            window.titlebarAppearsTransparent = true
            window.isMovableByWindowBackground = false
            window.appearance = NSAppearance(named: .aqua)
            window.backgroundColor = .white
            window.isReleasedWhenClosed = false
            window.delegate = self
            let view = NSHostingView(rootView: WelcomeView(account: account, signIn: { [weak self] in await self?.signIn() }, finish: { [weak self] in self?.finishWelcome() }).environment(updater))
            view.sizingOptions = []
            window.contentView = view
            window.setContentSize(WelcomeView.size)
            window.center()
            welcome = window
        }
        NSApp.setActivationPolicy(.regular)
        welcome?.makeKeyAndOrderFront(nil)
        if isLocked { dashboard?.close() }
        NSApp.activate()
    }

    /// From the menu. The answer shows in the window this opens.
    @objc func checkForUpdates() {
        openDashboard()
        Task { await updater.check() }
    }

    private func finishWelcome() {
        welcome?.close()
        // Shows where Tallow lives by opening it there.
        openPanel(takingFocus: true)
    }

    private func checkFriends() {
        guard let account else { return }
        if account.watched.isEmpty {
            if let watchActivity { ProcessInfo.processInfo.endActivity(watchActivity) }
            watchActivity = nil
            return
        }
        if watchActivity == nil {
            // Without this, App Nap can hold the news back for many minutes. The Mac may still sleep.
            watchActivity = ProcessInfo.processInfo.beginActivity(options: .userInitiatedAllowingIdleSystemSleep, reason: "Watching for friends who start studying")
        }
        Task { await account.checkIn() }
    }

    private func tell(_ friend: Person, _ started: Bool) {
        let today = friend.seconds(on: model.today)
        if started {
            post("\(friend.name) started studying", friend.topic(at: Date()) ?? "", friend.id)
        } else {
            post("\(friend.name) stopped studying", today >= 60 ? "\(TimeText.short(today)) today" : "", friend.id)
        }
    }

    /// Waits a moment, so a burst of changes is sent once.
    private func shareSoon(checkingIn: Bool = false) {
        guard let account, account.stage != .signedOut, pendingShare == nil else { return }
        pendingShare = Task {
            try? await Task.sleep(for: .seconds(1))
            pendingShare = nil
            if checkingIn, account.stage == .loading { await account.load() }
            await account.share(model)
        }
    }

    /// Set by the self-check, which can't use a real browser.
    var browser: ((URL) async throws -> URL?)?

    private func signIn() async {
        guard let account else { return }
        let browser = browser ?? webSignIn.open
        await account.signIn(browser: browser)
        NSApp.activate()
        await account.share(model)
    }

    func applicationWillTerminate(_ notification: Notification) { model.study.save() }

    /// Opening the app again shows the panel, or the dashboard when that is open.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        if welcome?.isVisible == true { openWelcome() } else { openDashboard() }
        return false
    }

    // MARK: Dashboard

    func openDashboard(_ page: DashboardView.Page = .day) {
        if isLocked { return openWelcome() }
        welcome?.close()
        popover.performClose(nil)
        if dashboard == nil {
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 980, height: 680),
                                  styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
            window.title = "Tallow"
            window.titleVisibility = .hidden
            window.titlebarAppearsTransparent = true
            window.appearance = NSAppearance(named: .aqua)
            window.backgroundColor = .white
            window.isReleasedWhenClosed = false
            window.contentMinSize = NSSize(width: 860, height: 560)
            window.delegate = self
            window.center()
            window.setFrameAutosaveName("dashboard")
            dashboard = window
        }
        if dashboard?.isVisible != true || page != .day {
            // Built fresh each time, so it opens on today.
            let view = NSHostingView(rootView: DashboardView(model: model, account: account, page: page, signIn: { [weak self] in self?.openWelcome() },
                                                                  allowNotifications: { [weak self] in await self?.allowNotifications() ?? false }).environment(updater))
            view.sizingOptions = []
            dashboard?.contentView = view
        }
        model.refreshClock()
        if minutes == nil {
            let timer = Timer(timeInterval: 20, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.model.refreshClock() }
            }
            RunLoop.main.add(timer, forMode: .common)
            minutes = timer
        }
        // A window this size belongs in the Dock and the app switcher.
        NSApp.setActivationPolicy(.regular)
        dashboard?.makeKeyAndOrderFront(nil)
        NSApp.activate()
    }

    func windowWillClose(_ notification: Notification) {
        let closing = notification.object as? NSWindow
        if closing === dashboard {
            minutes?.invalidate()
            minutes = nil
        }
        // In the Dock only while a window is open.
        if ![dashboard, welcome].contains(where: { $0 !== closing && $0?.isVisible == true }) { NSApp.setActivationPolicy(.accessory) }
    }

    // MARK: Panel

    @objc func togglePanel() {
        if popover.isShown { popover.performClose(nil) } else if isLocked { openWelcome() } else { openPanel(takingFocus: true) }
    }

    private func openPanel(takingFocus: Bool) {
        guard let button = item.button else { return }
        model.refreshClock()
        // When it opens by itself, a click already under way in another app shouldn't dismiss it.
        popover.behavior = takingFocus && !ignoresOutsideClicks ? .transient : .applicationDefined
        staysOpenUntil = takingFocus ? .distantPast : Date() + 2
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
                guard let self, !self.ignoresOutsideClicks, Date() >= self.staysOpenUntil else { return }
                self.lastClose = "click in another app"
                self.popover.performClose(nil)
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
        // Seen, so the next time it opens it is ready for a new name.
        if model.isFinished && !model.isPomodoro { model.cancel() }
    }

    // MARK: Keeping up with the model

    private func refresh() {
        drawStatusItem()
        updateFloating()
        scheduleTick()
        shareSoon()
        // After the change is done, as this may close the window it came from.
        if isLocked { DispatchQueue.main.async { [weak self] in self?.lock() } }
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

/// The standard menus, so copy, paste, close and quit work from the keyboard.
enum MainMenu {
    @MainActor static func make() -> NSMenu {
        let bar = NSMenu()
        func add(_ title: String, _ items: [NSMenuItem]) {
            let menu = NSMenu(title: title)
            items.forEach(menu.addItem)
            let item = NSMenuItem()
            item.submenu = menu
            bar.addItem(item)
        }
        func item(_ title: String, _ action: Selector, _ key: String) -> NSMenuItem { NSMenuItem(title: title, action: action, keyEquivalent: key) }
        add("Tallow", [item("Check for Updates…", #selector(AppDelegate.checkForUpdates), ""), .separator(), item("Hide Tallow", #selector(NSApplication.hide(_:)), "h"), .separator(),
                       item("Quit Tallow", #selector(NSApplication.terminate(_:)), "q")])
        add("Edit", [item("Undo", Selector(("undo:")), "z"), item("Redo", Selector(("redo:")), "Z"), .separator(),
                     item("Cut", #selector(NSText.cut(_:)), "x"), item("Copy", #selector(NSText.copy(_:)), "c"),
                     item("Paste", #selector(NSText.paste(_:)), "v"), item("Select All", #selector(NSText.selectAll(_:)), "a")])
        add("Window", [item("Close", #selector(NSWindow.performClose(_:)), "w"), item("Minimize", #selector(NSWindow.performMiniaturize(_:)), "m")])
        return bar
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
