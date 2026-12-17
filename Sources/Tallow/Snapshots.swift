#if DEBUG
import AppKit
import SwiftUI
import TallowCore

/// Renders each screen to a PNG for design checks: `swift run Tallow --snapshots <folder>`.
@MainActor enum Snapshots {
    static func write(to folder: URL) {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        NSApplication.shared.applicationIconImage = NSImage(contentsOfFile: "Sources/Tallow/Resources/Tallow.icns")
        do {
            let dark = false, suffix = "light"
            shoot("idle-\(suffix)", dark, folder) { _, _ in }
            shoot("running-\(suffix)", dark, folder) { m, pass in m.start(minutes: 45); pass(754) }
            shoot("named-\(suffix)", dark, folder) { m, pass in sample(m); pass(760) }
            for week in [false, true] {
                shoot(week ? "dashboard-week" : "dashboard-day", dark, folder, view: { AnyView(DashboardView(model: $0, account: account(friends), page: week ? .week : .day).frame(width: 980, height: 680)) }) { m, pass in
                    sample(m); pass(760)
                }
            }
            shoot("dashboard-empty", dark, folder, view: { AnyView(DashboardView(model: $0).frame(width: 980, height: 680)) }) { _, _ in }
            for (name, reply) in [("friends", friends), ("friends-signed-out", nil)] {
                let account = account(reply)
                shoot(name, dark, folder, view: { AnyView(DashboardView(model: $0, account: account, page: .friends).frame(width: 980, height: 680)) }) { m, pass in
                    sample(m); pass(760)
                }
            }
            let release = Release(Data(#"{"tag_name":"v1.3","html_url":"https://github.com/tomtan2007/tallow/releases","assets":[{"name":"Tallow.zip","browser_download_url":"https://github.com/tomtan2007/tallow/a.zip","digest":"sha256:\#(String(repeating: "0", count: 64))"}]}"#.utf8))!
            for (name, state) in [("available", Updater.State.available(release)), ("installing", .installing(release)), ("failed", .failed("The download didn’t finish. Check your connection and try again.", release))] {
                let updater = Updater(defaults: UserDefaults(suiteName: "tallow-snapshots-update")!, state: state)
                shoot("update-\(name)", dark, folder, view: { AnyView(DashboardView(model: $0).frame(width: 980, height: 680).environment(updater)) }) { m, pass in sample(m); pass(760) }
                shoot("update-settings-\(name)", dark, folder, view: { AnyView(SettingsView(model: $0, sounds: SoundPlayer(), onDone: {}).frame(width: 300, height: 1000).foregroundStyle(Theme.ink).environment(updater)) }) { _, _ in }
                shoot("update-panel-\(name)", dark, folder, view: { AnyView(PanelView(model: $0, sounds: SoundPlayer()).environment(updater)) }) { _, _ in }
            }
            shoot("friend-detail", dark, folder, view: { m in
                let a = account(friends), id = UUID(uuidString: "00000000-0000-0000-0000-000000000002")!
                return AnyView(FriendsView(model: m, account: a, signIn: {}, allowNotifications: { true }, opened: id)
                    .padding(32).frame(width: 696, height: 680, alignment: .topLeading).foregroundStyle(Theme.ink).tint(Theme.ink))
            }) { m, pass in sample(m); pass(760) }
            for (name, reply) in [("welcome", nil), ("welcome-profile", #"{"me":null,"people":[]}"#), ("welcome-ready", friends)] {
                let account = account(reply)
                shoot(name, dark, folder, view: { _ in AnyView(WelcomeView(account: account, signIn: {}, finish: {}).task { await account.load() }) }, wait: 1.5) { _, _ in }
            }
            shoot("edit-profile", dark, folder, view: { m in
                AnyView(FriendsView(model: m, account: account(friends), signIn: {}, allowNotifications: { true }, opened: UUID(uuidString: "00000000-0000-0000-0000-000000000000")!)
                    .padding(32).frame(width: 696, height: 680, alignment: .topLeading).foregroundStyle(Theme.ink).tint(Theme.ink))
            }) { _, _ in }
            shoot("pomodoro-\(suffix)", dark, folder) { m, _ in m.setMode(.pomodoro) }
            shoot("break-\(suffix)", dark, folder) { m, pass in m.setMode(.pomodoro); m.skipRound(); m.start(); pass(120) }
            shoot("finished-\(suffix)", dark, folder) { m, pass in m.start(minutes: 10); pass(601) }
            shoot("long-\(suffix)", dark, folder) { m, pass in m.start(minutes: 750); m.togglePause(); pass(5) }
            shoot("settings-\(suffix)", dark, folder, view: { AnyView(SettingsView(model: $0, sounds: SoundPlayer(), onDone: {})
                .frame(width: 300, height: 400).foregroundStyle(Theme.ink)) }) { _, _ in }
            shoot("floating-\(suffix)", dark, folder, view: { AnyView(FloatingView(model: $0)) }) { m, pass in m.start(minutes: 25); pass(600) }
        }
    }

    /// An account whose server always gives the same answer.
    private static func account(_ reply: String?) -> Account {
        let saved = #"{"access":"a","refresh":"r","expires":9999999999,"user":"00000000-0000-0000-0000-000000000000","name":"Ana Ruiz"}"#
        return Account(server: Server(url: "https://example.com", key: "k")!, vault: SessionVault(load: { reply == nil ? nil : Data(saved.utf8) }, save: { _ in }),
                       send: { [photos] in (Data(($0.url!.path().hasSuffix("friend_photos") ? photos : reply ?? "").utf8), HTTPURLResponse(url: $0.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!) })
    }

    /// Drawn pictures for the made-up people, in the format the server sends.
    private static let photos: String = {
        func scene(_ sky: Int, _ sun: Int, _ far: Int, _ near: Int, _ x: CGFloat) -> String {
            let image = NSImage(size: NSSize(width: 128, height: 128), flipped: false) { all in
                func fill(_ hex: Int, _ path: NSBezierPath) { NSColor(hex: hex).setFill(); path.fill() }
                fill(sky, NSBezierPath(rect: all))
                fill(sun, NSBezierPath(ovalIn: NSRect(x: x, y: 62, width: 34, height: 34)))
                fill(far, NSBezierPath(ovalIn: NSRect(x: 128 - x - 60, y: -66, width: 150, height: 130)))
                fill(near, NSBezierPath(ovalIn: NSRect(x: x - 92, y: -84, width: 170, height: 130)))
                return true
            }
            let jpeg = NSBitmapImageRep(data: image.tiffRepresentation!)!.representation(using: .jpeg, properties: [.compressionFactor: 0.9])!
            return jpeg.base64EncodedString()
        }
        let scenes = [(0, scene(0xFBE7A6, 0xF29E7A, 0x8FC7A6, 0x2F7D5B, 64)), (2, scene(0x2D3A66, 0xFBE7A6, 0x8260CE, 0x1B2340, 34)), (3, scene(0xF9CBD3, 0xFFFFFF, 0xD4587A, 0x7A2D48, 52))]
        return "{" + scenes.map { #""00000000-0000-0000-0000-00000000000\#($0.0)":{"id":"p","photo":"\#($0.1)"}"# }.joined(separator: ",") + "}"
    }()

    /// Made-up friends.
    private static var friends: String {
        let week = StudyStore(url: nil).week(containing: Day(Date()))
        func person(_ n: Int, _ name: String, _ handle: String, _ status: String, studying: Bool = false, away: Bool = false, bio: String = "", full: Bool = false, details: String = "{}", _ hours: [Double] = []) -> String {
            let days = zip(week, hours).filter { $0.0 <= Day(Date()) }
                .map { String(format: "\"%04d-%02d-%02d\":%d", $0.0.year, $0.0.month, $0.0.day, Int($0.1 * 3600)) }.joined(separator: ",")
            return #"{"id":"00000000-0000-0000-0000-00000000000\#(n)","name":"\#(name)","handle":"\#(handle)","bio":"\#(bio)","photo_id":\#([2, 3].contains(n) ? "\"p\"" : "null"),"status":"\#(status)","studying_until":\#(studying ? "99999999999" : "null"),"away_until":\#(away ? "99999999999" : "null"),"sees_mine":\#(full),"shows_me":\#(details != "{}"),"days":{\#(days)},"details":\#(details)}"#
        }
        let today = Day(Date()), start = today.start().timeIntervalSince1970
        func session(_ name: String, _ subject: String, _ color: String, done: Bool = false, live: Bool = false, _ times: [(Double, Double)]) -> String {
            #"{"name":"\#(name)","subject":"\#(subject)","color":"\#(color)","done":\#(done),"live":\#(live),"spans":[\#(times.map { "[\(start + $0.0 * 3600),\(start + $0.1 * 3600)]" }.joined(separator: ","))]}"#
        }
        let chloe = #"{"\#(String(format: "%04d-%02d-%02d", today.year, today.month, today.day))":[\#([session("Organic synthesis", "Chemistry", "green", done: true, [(9.5, 10.4)]), session("Econ reading", "Economics", "pink", live: true, [(13.6, 14.2), (14.5, 15.3)]), session("Lab report", "Chemistry", "green", [])].joined(separator: ","))]}"#
        let people = [person(1, "Ben Okafor", "benok", "friend", [2, 3.2, 0, 4.1, 1.5, 2, 1]), person(2, "Chloe Park", "chloe_p", "friend", studying: true, bio: "Second-year chemistry. Library, third floor, by the window.", full: true, details: chloe, [0, 2.4, 3.6, 3, 2.2, 1, 3]),
                      person(3, "Dev Shah", "devshah", "friend", away: true, [1, 0.8, 2.1, 0, 0, 2, 0]), person(4, "Maya Lind", "mayalind", "incoming")]
        return #"{"me":{"id":"00000000-0000-0000-0000-000000000000","handle":"ana_studies","name":"Ana Ruiz","bio":"Biology and too much coffee. Finals on the 21st.","photo_id":"p"},"people":[\#(people.joined(separator: ","))]}"#
    }

    /// Made-up study history, at 3:20 in the afternoon.
    private static func sample(_ m: AppModel) {
        let study = m.study
        let bio = study.addSubject("Biology")!.id, stats = study.addSubject("Statistics")!.id, essay = study.addSubject("Writing")!.id
        func add(_ name: String, _ subject: UUID, _ daysAgo: Int, done: Bool = true, _ times: [(Double, Double)]) -> UUID {
            let day = m.today.adding(-daysAgo), id = study.addSession(name, subjectID: subject, on: day)
            study.edit(id) { s in
                s.done = done
                s.spans = times.map { Span(start: day.start() + $0.0 * 3600, end: day.start() + $0.1 * 3600) }
            }
            return id
        }
        for ago in 1..<27 where ago % 6 != 4 {
            let shift = Double(ago % 4) * 0.7
            _ = add("Lecture notes", bio, ago, [(9 + shift, 10 + shift * 1.2)])
            if ago % 2 == 1 { _ = add("Problem set", stats, ago, [(13.5 + shift, 14.8 + shift)]) }
            if ago % 3 == 0 { _ = add("Draft essay", essay, ago, [(19, 20.2 + shift / 2)]) }
        }
        _ = add("Review flashcards", bio, 0, [(8.75, 9.25), (9.4, 9.8)])
        let reading = add("Read chapter 4", bio, 0, done: false, [(10.1, 10.9)])
        _ = add("Problem set 6", stats, 0, [(12.8, 13.9)])
        _ = add("Practice exam", stats, 0, done: false, [])
        _ = add("Outline the introduction", essay, 0, done: false, [])
        m.start(session: reading)
    }

    private final class Clock { var now = Calendar.current.date(bySettingHour: 15, minute: 20, second: 0, of: Date())! }

    private static func shoot(_ name: String, _ dark: Bool, _ folder: URL,
                              view: (AppModel) -> AnyView = { AnyView(PanelView(model: $0, sounds: SoundPlayer())) },
                              wait: TimeInterval = 0.3, setUp: (AppModel, (TimeInterval) -> Void) -> Void) {
        let suite = "tallow-snapshots"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        let clock = Clock()
        let model = AppModel(defaults: defaults, clock: { clock.now })
        setUp(model) { clock.now += $0; model.tick() }
        let host = NSHostingView(rootView: view(model).environment(\.controlActiveState, .key).background(Color.white))
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: host.fittingSize), styleMask: .borderless, backing: .buffered, defer: false)
        window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        window.contentView = host
        window.layoutIfNeeded()
        RunLoop.main.run(until: Date() + wait)
        guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return }
        host.cacheDisplay(in: host.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: folder.appendingPathComponent("\(name).png"))
        defaults.removePersistentDomain(forName: suite)
    }
}
#endif
