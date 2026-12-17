#if DEBUG
import AppKit
import SwiftUI
import TallowCore

/// Renders each screen to a PNG for design checks: `swift run Tallow --snapshots <folder>`.
@MainActor enum Snapshots {
    static func write(to folder: URL) {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        do {
            let dark = false, suffix = "light"
            shoot("idle-\(suffix)", dark, folder) { _, _ in }
            shoot("running-\(suffix)", dark, folder) { m, pass in m.start(minutes: 45); pass(754) }
            shoot("named-\(suffix)", dark, folder) { m, pass in sample(m); pass(300) }
            for week in [false, true] {
                shoot(week ? "dashboard-week" : "dashboard-day", dark, folder, view: { AnyView(DashboardView(model: $0, showsWeek: week).frame(width: 980, height: 680)) }) { m, pass in
                    sample(m); pass(760)
                }
            }
            shoot("dashboard-empty", dark, folder, view: { AnyView(DashboardView(model: $0).frame(width: 980, height: 680)) }) { _, _ in }
            shoot("pomodoro-\(suffix)", dark, folder) { m, _ in m.setMode(.pomodoro) }
            shoot("break-\(suffix)", dark, folder) { m, pass in m.setMode(.pomodoro); m.skipRound(); m.start(); pass(120) }
            shoot("finished-\(suffix)", dark, folder) { m, pass in m.start(minutes: 10); pass(601) }
            shoot("long-\(suffix)", dark, folder) { m, pass in m.start(minutes: 750); m.togglePause(); pass(5) }
            shoot("settings-\(suffix)", dark, folder, view: { AnyView(SettingsView(model: $0, sounds: SoundPlayer(), onDone: {})
                .frame(width: 300, height: 400).foregroundStyle(Theme.ink)) }) { _, _ in }
            shoot("floating-\(suffix)", dark, folder, view: { AnyView(FloatingView(model: $0)) }) { m, pass in m.start(minutes: 25); pass(600) }
        }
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
                              setUp: (AppModel, (TimeInterval) -> Void) -> Void) {
        let suite = "tallow-snapshots"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        let clock = Clock()
        let model = AppModel(defaults: defaults, clock: { clock.now })
        setUp(model) { clock.now += $0; model.tick() }
        let host = NSHostingView(rootView: view(model).background(Color.white))
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: host.fittingSize), styleMask: .borderless, backing: .buffered, defer: false)
        window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        window.contentView = host
        window.layoutIfNeeded()
        RunLoop.main.run(until: Date() + 0.3)
        guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return }
        host.cacheDisplay(in: host.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: folder.appendingPathComponent("\(name).png"))
        defaults.removePersistentDomain(forName: suite)
    }
}
#endif
