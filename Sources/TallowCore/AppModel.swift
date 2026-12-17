import Foundation
import Observation

@MainActor @Observable
public final class AppModel {
    public private(set) var engine: TimerEngine
    public private(set) var sequence: RoundSequence
    /// The moment views should draw. Advances while a timer runs.
    public private(set) var now: Date
    /// The length that is set when no timer is active.
    public private(set) var draft: Int
    public var settings: Settings {
        didSet {
            save(settings, "settings")
            onChange?()
        }
    }

    @ObservationIgnored public var onFinish: (() -> Void)?
    @ObservationIgnored public var onChange: (() -> Void)?
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let clock: () -> Date

    public init(defaults: UserDefaults = .standard, clock: @escaping () -> Date = { Date() }) {
        func load<T: Decodable>(_ key: String, _ type: T.Type) -> T? {
            defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(type, from: $0) }
        }
        self.defaults = defaults
        self.clock = clock
        let start = clock()
        let settings = load("settings", Settings.self) ?? Settings()
        var engine = load("engine", TimerEngine.self) ?? TimerEngine()
        // A timer that ran out while the app was closed is over; don't ring late.
        if !engine.isActive || engine.finishIfDue(at: start) { engine.cancel() }
        self.settings = settings
        self.engine = engine
        sequence = load("sequence", RoundSequence.self) ?? RoundSequence()
        draft = settings.lastSeconds
        now = start
    }

    // MARK: Reading

    public var isRunning: Bool {
        if case .running = engine.state { true } else { false }
    }
    public var isPaused: Bool {
        if case .paused = engine.state { true } else { false }
    }
    public var isFinished: Bool { engine.state == .finished }
    public var isPomodoro: Bool { settings.mode == .pomodoro }

    /// The length Start would use.
    public var plannedSeconds: Int {
        isPomodoro ? settings.plan.minutes(for: sequence.round) * 60 : draft
    }
    public var remaining: TimeInterval { engine.remaining(at: now) }
    /// What the clock face and bar show.
    public var shownSeconds: TimeInterval {
        engine.isActive ? remaining : TimeInterval(plannedSeconds)
    }
    /// While setting a time, a full bar is an hour, or the whole timer when that is longer.
    public var draftScale: TimeInterval { max(3600, TimeInterval(draft)) }
    public var endsAt: Date? {
        if case .running(let end) = engine.state { end } else { nil }
    }

    // MARK: Acting

    public func setDraft(seconds: Int) {
        guard !engine.isActive, !isPomodoro else { return }
        if isFinished { engine.cancel() }
        draft = min(max(1, seconds), TimeText.longest)
        changed()
    }

    public func setMode(_ mode: Mode) {
        guard !engine.isActive, mode != settings.mode else { return }
        engine.cancel()
        settings.mode = mode
        changed()
    }

    public func start() {
        guard !engine.isActive else { return }
        if !isPomodoro { settings.lastSeconds = draft }
        engine.start(seconds: plannedSeconds, at: clock())
        changed()
    }

    public func start(minutes: Int) {
        setDraft(seconds: minutes * 60)
        start()
    }

    public func togglePause() {
        if isRunning { engine.pause(at: clock()) } else { engine.resume(at: clock()) }
        changed()
    }

    public func add(minutes: Int) {
        engine.add(seconds: minutes * 60, at: clock())
        changed()
    }

    public func cancel() {
        engine.cancel()
        changed()
    }

    public func skipRound() {
        engine.cancel()
        sequence.advance(plan: settings.plan)
        changed()
    }

    public func restartRounds() {
        engine.cancel()
        sequence = RoundSequence()
        changed()
    }

    /// Call about once a second while a timer runs.
    public func tick() {
        now = clock()
        guard engine.finishIfDue(at: now) else { return }
        if isPomodoro {
            sequence.advance(plan: settings.plan)
            if settings.startsNextRound { engine.start(seconds: plannedSeconds, at: now) }
        }
        changed()
        onFinish?()
    }

    private func changed() {
        now = clock()
        save(engine, "engine")
        save(sequence, "sequence")
        onChange?()
    }

    private func save(_ value: some Encodable, _ key: String) {
        defaults.set(try? JSONEncoder().encode(value), forKey: key)
    }
}
