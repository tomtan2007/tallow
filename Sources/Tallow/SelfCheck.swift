#if DEBUG
import AppKit
import ImageIO
import TallowCore

/// Drives the real app with mouse and key events: `Tallow --self-check <folder for images>`.
@MainActor enum SelfCheck {
    private static let suite = "tallow-self-check"
    private static var failures = 0
    static let studyFile = FileManager.default.temporaryDirectory.appending(path: "tallow-self-check-\(UUID().uuidString)/study.json")

    static func defaults(named suite: String = suite) -> UserDefaults {
        let d = UserDefaults(suiteName: suite)!
        d.removePersistentDomain(forName: suite)
        return d
    }

    /// With TALLOW_SERVER set to a running Server/local.mjs, friends are checked too.
    static func delegate() -> AppDelegate {
        let server = Server(url: ProcessInfo.processInfo.environment["TALLOW_SERVER"], key: "local")
        let app = AppDelegate(defaults: defaults(), studyFile: studyFile, server: server, vault: memory())
        app.looksForUpdates = false
        return app
    }

    /// Never the real sign-in.
    private static func memory() -> SessionVault {
        final class Box { var data: Data? }
        let box = Box()
        return SessionVault(load: { box.data }, save: { box.data = $0 })
    }

    private final class Stay: NSObject, URLSessionTaskDelegate, Sendable {
        func urlSession(_ s: URLSession, task: URLSessionTask, willPerformHTTPRedirection r: HTTPURLResponse, newRequest: URLRequest) async -> URLRequest? { nil }
    }

    /// Stands in for the browser: the local server sends people straight back.
    private static func browse(_ url: URL) async throws -> URL? {
        let (_, reply) = try await URLSession.shared.data(for: URLRequest(url: url), delegate: Stay())
        return (reply as? HTTPURLResponse)?.value(forHTTPHeaderField: "Location").flatMap { URL(string: $0) }
    }

    private static let tag = String(UUID().uuidString.prefix(6)).lowercased()

    private static let play: (CGFloat, CGFloat) = (785, 132)

    /// First launch, from the welcome window to the timer.
    private static func welcome(_ app: AppDelegate, _ folder: URL) async {
        guard let account = app.account else { return }
        app.browser = browse
        NSApp.activate(); await wait(0.5)
        guard let w = app.welcome, w.isVisible else { return check("the welcome window opens first", false) }
        check("the welcome window opens first", !app.popover.isShown && NSApp.activationPolicy() == .regular)
        app.togglePanel(); await wait(0.4)
        check("the menu bar leads back to it, not the timer", !app.popover.isShown && w.isVisible)
        app.openDashboard(); await wait(0.4)
        check("and so does the dashboard", app.dashboard == nil)
        shoot(w, "live-welcome", folder)
        await click(w, play.0, play.1); await wait(2.3)
        shoot(w, "live-welcome-trying", folder)
        check("trying the timer leaves the real one alone", !app.model.engine.isActive && app.model.study.sessions.isEmpty)
        app.browser = { _ in throw URLError(.notConnectedToInternet) }
        await click(w, 225, 448); await wait(0.6)
        check("a failed sign-in says why (\(account.problem ?? ""))", account.stage == .signedOut && account.problem != nil)
        shoot(w, "live-welcome-problem", folder)
        app.browser = browse
        await click(w, 225, 448); await wait(1.5)
        check("signing in asks for a profile", account.stage == .needsProfile)
        await fill(w, 240, 248, "Me \(tag)!")
        if let picture = ProcessInfo.processInfo.environment["TALLOW_PICTURE"] {
            Photos.choose = { URL(fileURLWithPath: picture) }
            await click(w, 180, 294); await wait(0.4)
        }
        shoot(w, "live-welcome-profile", folder)
        await click(w, 225, 460); await wait(1.5)
        check("a profile is made, with a tidy handle (\(account.me?.handle ?? account.problem ?? ""))", account.me?.handle == "me\(tag)")
        if ProcessInfo.processInfo.environment["TALLOW_PICTURE"] != nil { check("with its photo", account.photos.count == 1) }
        shoot(w, "live-welcome-ready", folder)
        await click(w, 225, 491); await wait(0.8)
        check("finishing opens the timer in the menu bar", !w.isVisible && app.popover.isShown)
    }

    private static func friends(_ app: AppDelegate, _ d: NSWindow, _ folder: URL) async {
        guard let account = app.account, let server = Server(url: ProcessInfo.processInfo.environment["TALLOW_SERVER"], key: "local") else { return }
        await click(d, 924, 57)
        shoot(d, "live-friends-empty", folder)

        let other = Account(server: server, vault: memory(), defaults: defaults(named: suite + "-other"))
        await other.signIn(browser: browse)
        await other.createProfile(handle: "you\(tag)", name: "Ben Okafor")
        _ = await other.addFriend("me\(tag)")
        await account.load(); await wait(0.5)
        shoot(d, "live-friends-request", folder)
        await click(d, 911, 264); await wait(1)
        check("Accept makes a friend", account.friends.map(\.name) == ["Ben Okafor"])
        if let picture = ProcessInfo.processInfo.environment["TALLOW_PICTURE"] {
            await click(d, 450, 280); await wait(0.4)
            Photos.choose = { URL(fileURLWithPath: "/etc/hosts") }
            await click(d, 480, 216); await wait(0.4)
            shoot(d, "live-profile-bad-file", folder)
            Photos.choose = { URL(fileURLWithPath: picture) }
            await click(d, 480, 216); await wait(0.4)
            await fill(d, 500, 318, "Mia Ruiz")
            await fill(d, 500, 358, "You \(tag)")
            await fill(d, 500, 397, "Finals on the 21st.")
            await click(d, 379, 502); await wait(1.2)
            check("a taken handle is explained, and nothing is saved (\(account.problem ?? ""))", account.problem?.contains("taken") == true && account.me?.name != "Mia Ruiz")
            shoot(d, "live-profile-taken", folder)
            await fill(d, 500, 358, "mia\(tag)")
            await click(d, 379, 534); await wait(1.5)
            check("name, handle and bio change (\(account.me?.handle ?? ""))", account.me?.name == "Mia Ruiz" && account.me?.handle == "mia\(tag)" && account.me?.bio == "Finals on the 21st.")
            await other.load()
            let photo = other.friends.first.flatMap { other.photos[$0.id] } ?? Data()
            let details = CGImageSourceCreateWithData(photo as CFData, nil).flatMap { CGImageSourceCopyPropertiesAtIndex($0, 0, nil) as? [String: Any] } ?? [:]
            check("a friend sees the photo, small and square (\(photo.count) bytes)", details["PixelWidth"] as? Int == 256 && details["PixelHeight"] as? Int == 256)
            check("without its location or camera", !details.isEmpty && details["{GPS}"] == nil && !String(decoding: photo, as: UTF8.self).contains("SecretCam"))
            shoot(d, "live-profile-saved", folder)
            await click(d, 450, 280); await wait(0.4)
            await click(d, 565, 216); await wait(0.3); await click(d, 379, 502); await wait(1.2)
            check("the photo can be removed", account.me != nil && account.photos.isEmpty && account.me?.bio == "Finals on the 21st.")
        }
        app.model.start(minutes: 25); await wait(2.5)
        await other.load()
        check("starting a timer shows friends you're studying", other.friends.first?.isStudying(at: Date()) == true)
        shoot(d, "live-friends", folder)
        app.model.cancel(); await wait(2)
        await other.load()
        check("stopping it stops that", other.friends.first?.isStudying(at: Date()) == false)

        var notes: [String] = []
        app.allowNotifications = { true }
        app.post = { title, body, _ in notes.append("\(title): \(body)") }
        await click(d, 450, 336); await wait(0.4)
        await click(d, 926, 222); await wait(1.2)
        check("a friend can be given full visibility", account.friends.first?.seesMine == true)
        await click(d, 926, 278); await wait(0.5)
        check("and watched", account.watched.count == 1)
        app.model.setFocusName("Essay plan"); app.model.start(minutes: 25); await wait(2.5)
        await other.load()
        check("they now see what you study (\(other.friends.first?.topic(at: Date()) ?? "nothing"))", other.friends.first?.topic(at: Date()) == "Essay plan")
        app.model.cancel()

        let theirs = AppModel(defaults: defaults(named: suite + "-theirs"), study: StudyStore(url: nil))
        await other.setFullVisibility(true, for: other.friends[0])
        theirs.study.addSubject("Chemistry"); theirs.setFocusSubject(theirs.study.subjects[0].id)
        theirs.setFocusName("Lab report"); theirs.start(minutes: 25)
        await other.share(theirs); await account.checkIn()
        check("their start is announced (\(notes.last ?? "nothing"))", notes == ["Ben Okafor started studying: Lab report"])
        await wait(1.5)
        shoot(d, "live-friend-detail", folder)
        theirs.togglePause(); await other.share(theirs); await account.checkIn()
        check("their pause is not", notes.count == 1 && account.friends.first?.isAway(at: Date()) == true)
        theirs.cancel(); await other.share(theirs); await account.checkIn()
        check("their stop is (\(notes.last ?? "nothing"))", notes.count == 2 && notes[1].hasPrefix("Ben Okafor stopped studying"))
        await click(d, 926, 222); await wait(1.2)
        await other.load()
        check("full visibility can be taken back", other.friends.first?.showsMe == false && other.friends.first?.study().sessions.isEmpty == true)
        await click(d, 350, 91); await wait(0.4)
        shoot(d, "live-friends-watched", folder)
        await fill(d, 450, 198, "nobody\(tag)"); key(d, "\r", 36); await wait(1)
        check("an unknown handle is explained (\(account.problem ?? "nothing shown"))", account.problem?.contains("No one") == true)
        shoot(d, "live-friends-problem", folder)
        NSApp.activate(); await wait(0.5)
        await account.deleteAccount(); await wait(1); await other.load()
        check("deleting the account shows the welcome window", app.welcome?.isVisible == true && !d.isVisible)
        check("and leaves the friend's list", account.stage == .signedOut && other.people.isEmpty)
        await account.signIn(browser: browse); await account.createProfile(handle: "again\(tag)", name: "Ana")
        app.openDashboard(); await wait(1)
        check("signing in opens it up", d.isVisible && app.welcome?.isVisible != true)
        app.model.start(minutes: 25); await wait(0.5)
        await account.signOut(); await wait(1)
        check("signing out leaves a running timer alone", app.model.isRunning && d.isVisible && app.welcome?.isVisible != true)
        NSApp.activate(); await wait(0.5)
        app.model.cancel(); await wait(1)
        check("then sign-in comes first again", app.welcome?.isVisible == true && !d.isVisible && NSApp.activationPolicy() == .regular)
        app.openDashboard(); await wait(0.5)
        check("the dashboard stays shut while signed out", !d.isVisible)
        app.welcome?.performClose(nil); await wait(0.5)
        check("closing the welcome window removes the Dock icon", app.welcome?.isVisible != true && NSApp.activationPolicy() == .accessory)
        await other.deleteAccount()

        Keychain.save(Data("one".utf8), "self-check"); Keychain.save(Data("two".utf8), "self-check")
        check("the keychain keeps and replaces a sign-in", Keychain.load("self-check") == Data("two".utf8))
        Keychain.save(nil, "self-check")
        check("and forgets it", Keychain.load("self-check") == nil)
    }

    static func run(_ app: AppDelegate, saving folder: URL) {
        Task { @MainActor in
            await wait(1)
            let m = app.model
            m.settings.volume = 0
            app.ignoresOutsideClicks = true
            if app.account == nil {
                check("opening Tallow shows the dashboard", app.dashboard?.isVisible == true && NSApp.activationPolicy() == .regular)
                app.dashboard?.close(); await wait(0.4)
                _ = app.applicationShouldHandleReopen(NSApp, hasVisibleWindows: false); await wait(0.4)
                check("and so does opening it again", app.dashboard?.isVisible == true && !app.popover.isShown)
                app.dashboard?.close(); await wait(0.4)
            }
            await welcome(app, folder)
            // The panel closes when another app is in front, so wait for a turn with focus.
            for _ in 0..<10 where !(app.popover.isShown && NSApp.isActive) {
                if app.popover.isShown { app.togglePanel(); await wait(0.5) }
                app.togglePanel()
                await wait(1)
            }
            guard let w = app.popover.contentViewController?.view.window else { print("FAIL no panel"); exit(1) }
            check("panel opens from the menu bar", app.popover.isShown)
            shoot(w, "live-idle", folder)

            mouse(w, .leftMouseDown, 80, 112); mouse(w, .leftMouseDragged, 150, 112); mouse(w, .leftMouseDragged, 216, 112); mouse(w, .leftMouseUp, 216, 112)
            await wait(0.3)
            check("dragging the bar sets 45 minutes (got \(m.draft / 60))", m.draft == 2700)

            await fill(w, 120, 80, "Read chapter 4")
            check("a session can be named (\(m.focus.name))", m.focus.name == "Read chapter 4" && !m.engine.isActive)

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
            await click(w, 40, 143)
            check("Add 5 minutes", m.remaining > before + 290)
            await click(w, 264, 143)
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
            let opened = app.popover.isShown && m.isFinished
            check("panel opens itself at zero", opened)
            if !opened { print("     shown: \(app.popover.isShown), state: \(m.engine.state), last close: \(app.lastClose)") }
            check("without taking focus (active before: \(active), after: \(NSApp.isActive))", !NSApp.isActive)
            if let w = app.popover.contentViewController?.view.window { shoot(w, "live-finished", folder) }

            m.settings.showsFloating = true
            m.start(minutes: 25)
            await wait(0.5)
            check("floating display shows above other windows", app.floating?.isVisible == true && app.floating?.level == .floating)
            if let f = app.floating { shoot(f, "live-floating", folder) }
            m.settings.showsFloating = false
            check("floating display hides", app.floating?.isVisible == false)

            m.cancel()
            app.openDashboard()
            await wait(1)
            let study = m.study
            guard let d = app.dashboard else { print("FAIL no dashboard"); exit(1) }
            check("dashboard opens, with a Dock icon", d.isVisible && NSApp.activationPolicy() == .regular)
            check("the panel's session was recorded", study.sessions.contains { $0.name == "Read chapter 4" })
            study.sessions.forEach { study.deleteSession($0.id) }
            await fill(d, 550, 299, "Essay plan"); key(d, "\r", 36); await wait(0.4)
            check("typing a name and Return adds a session", study.sessions.map(\.name) == ["Essay plan"])
            await click(d, 938, 386)
            check("play starts timing it", m.isRunning && m.activeSession?.name == "Essay plan")
            await wait(2.2)
            check("its time grows (\(study.sessions.first?.seconds ?? 0)s)", (study.sessions.first?.seconds ?? 0) >= 2)
            shoot(d, "live-dashboard", folder)
            await click(d, 938, 386)
            check("pause works from the dashboard", m.isPaused)
            await click(d, 842, 386)
            check("stop keeps the time", !m.engine.isActive && (study.sessions.first?.seconds ?? 0) >= 2)
            await click(d, 325, 386)
            check("the circle marks it done", study.sessions.first?.done == true)
            await fill(d, 150, 411, "Biology"); key(d, "\r", 36); await wait(0.4)
            check("a subject can be added", study.subjects.map(\.name) == ["Biology"])
            let biology = study.subjects.first?.id
            if let id = study.sessions.first?.id { study.edit(id) { $0.subjectID = biology; $0.done = false } }
            await wait(0.4)
            shoot(d, "live-dashboard-idle", folder)
            await click(d, 412, 354); await wait(0.4)
            shoot(d, "live-dashboard-adding", folder)
            for name in ["Flashcards", "Past paper"] {
                (d.firstResponder as? NSTextView)?.insertText(name, replacementRange: NSRange(location: NSNotFound, length: 0))
                await wait(0.2); key(d, "\r", 36); await wait(0.4)
            }
            check("the plus adds several to its own subject (\(study.sessions.map(\.name)))",
                  study.sessions.map(\.name) == ["Essay plan", "Flashcards", "Past paper"] && study.sessions.allSatisfy { $0.subjectID == biology })
            (d.firstResponder as? NSTextView)?.insertText("Nothing", replacementRange: NSRange(location: NSNotFound, length: 0)); await wait(0.2)
            key(d, "\u{1B}", 53); await wait(0.4)
            check("Escape closes it without adding", study.sessions.count == 3)
            shoot(d, "live-dashboard-added", folder)
            await click(d, app.account == nil ? 930 : 867, 57)
            shoot(d, "live-week", folder)
            let reread = StudyStore(url: studyFile)
            check("everything is saved to disk", reread.sessions == study.sessions && reread.subjects == study.subjects && !reread.sessions.isEmpty)
            await friends(app, d, folder)
            app.account == nil ? d.performClose(nil) : d.close()
            await wait(0.5)
            check("closing it removes the Dock icon", !d.isVisible && NSApp.activationPolicy() == .accessory)
            try? FileManager.default.removeItem(at: studyFile.deletingLastPathComponent())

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
        if !ok {
            failures += 1
            print("     key window: \(NSApp.keyWindow.map { "\(type(of: $0)) \($0.frame.size)" } ?? "none"), active: \(NSApp.isActive)")
        }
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

    /// Clicks a text field and replaces what is in it.
    private static func fill(_ w: NSWindow, _ x: CGFloat, _ y: CGFloat, _ text: String) async {
        await click(w, x, y)
        (w.firstResponder as? NSTextView)?.selectAll(nil)
        (w.firstResponder as? NSTextView)?.insertText(text, replacementRange: NSRange(location: NSNotFound, length: 0))
        await wait(0.2)
    }

    private static func enter(_ w: NSWindow, _ text: String) async {
        await fill(w, 60, 41, text)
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
