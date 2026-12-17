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
            shoot("pomodoro-\(suffix)", dark, folder) { m, _ in m.setMode(.pomodoro) }
            shoot("break-\(suffix)", dark, folder) { m, pass in m.setMode(.pomodoro); m.skipRound(); m.start(); pass(120) }
            shoot("finished-\(suffix)", dark, folder) { m, pass in m.start(minutes: 10); pass(601) }
            shoot("long-\(suffix)", dark, folder) { m, pass in m.start(minutes: 750); m.togglePause(); pass(5) }
            shoot("settings-\(suffix)", dark, folder, view: { AnyView(SettingsView(model: $0, sounds: SoundPlayer(), onDone: {})
                .frame(width: 300, height: 400).foregroundStyle(Theme.ink)) }) { _, _ in }
            shoot("floating-\(suffix)", dark, folder, view: { AnyView(FloatingView(model: $0)) }) { m, pass in m.start(minutes: 25); pass(600) }
        }
    }

    private final class Clock { var now = Date() }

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
