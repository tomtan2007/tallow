import Foundation
import Observation

/// What the next timer is for, and the session it is adding time to.
public struct Focus: Codable, Equatable, Sendable {
    public internal(set) var name = ""
    public internal(set) var subjectID: UUID?
    /// The session to continue, and the day that choice was made.
    var sessionID: UUID?
    var chosenOn: Day?
    var isRecording = false
}

@MainActor @Observable
public final class AppModel {
    public let study: StudyStore
    public private(set) var focus: Focus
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
    @ObservationIgnored private var ticks = 0
    @ObservationIgnored private let clock: () -> Date

    public init(defaults: UserDefaults = .standard, study: StudyStore? = nil, clock: @escaping () -> Date = { Date() }) {
        func load<T: Decodable>(_ key: String, _ type: T.Type) -> T? {
            defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(type, from: $0) }
        }
        self.defaults = defaults
        self.clock = clock
        let start = clock()
        let settings = load("settings", Settings.self) ?? Settings()
        var engine = load("engine", TimerEngine.self) ?? TimerEngine()
        let study = study ?? StudyStore(url: nil)
        var focus = load("focus", Focus.self) ?? Focus()
        if focus.isRecording, let id = focus.sessionID {
            // The timer kept going while the app was closed, so the time counts.
            if case .running(let end) = engine.state {
                study.extendSpan(in: id, to: min(start, end), saving: true)
                if start >= end { study.endSpan(in: id); focus.isRecording = false }
            } else {
                study.endSpan(in: id)
                focus.isRecording = false
            }
        }
        self.study = study
        self.focus = focus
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
    public var today: Day { Day(now, calendar: study.calendar) }
    /// The session being timed right now, running or paused.
    public var activeSession: StudySession? {
        engine.isActive && !isBreak ? study.session(focus.sessionID) : nil
    }
    public var isBreak: Bool { isPomodoro && sequence.round != .focus }
    /// Paused, or between focus rounds: likely to be back.
    var isAway: Bool { isPaused && !isBreak || isPomodoro && (isFinished || isBreak && engine.isActive) }
    public var endsAt: Date? {
        if case .running(let end) = engine.state { end } else { nil }
    }

    // MARK: Choosing what to study

    public func setFocusName(_ name: String) {
        guard name != focus.name else { return }
        focus.name = name
        focus.sessionID = nil
        save(focus, "focus")
    }

    public func setFocusSubject(_ id: UUID?) {
        guard id != focus.subjectID else { return }
        focus.subjectID = id
        focus.sessionID = nil
        save(focus, "focus")
    }

    /// Makes a session the one the next timer adds to.
    public func choose(_ id: UUID) {
        guard !engine.isActive, let s = study.session(id) else { return }
        focus = Focus(name: s.name, subjectID: s.subjectID, sessionID: id, chosenOn: Day(clock(), calendar: study.calendar))
        save(focus, "focus")
    }

    /// Starts timing a session, going straight to a focus round in Pomodoro.
    public func start(session id: UUID) {
        guard !engine.isActive else { return }
        choose(id)
        if isBreak { sequence.advance(plan: settings.plan) }
        start()
    }

    /// Keeps the timer's own name and subject in step with an edit to its session.
    public func edit(session id: UUID, _ change: (inout StudySession) -> Void) {
        study.edit(id, change)
        guard focus.sessionID == id, let s = study.session(id) else { return }
        focus.name = s.name
        focus.subjectID = s.subjectID
        save(focus, "focus")
    }

    private func beginRecording() {
        guard !focus.isRecording, !isBreak else { return }
        let time = clock(), day = Day(time, calendar: study.calendar)
        let name = focus.name.trimmingCharacters(in: .whitespacesAndNewlines)
        let subject = study.subject(focus.subjectID)?.id
        let chosen = focus.chosenOn == day ? study.session(focus.sessionID)?.id : nil
        // Typing a name already on today's list continues that session.
        let same = study.sessions.first {
            $0.day == day && !name.isEmpty && $0.name.lowercased() == name.lowercased() && (subject == nil || $0.subjectID == subject)
        }?.id
        let id = chosen ?? same ?? study.addSession(name, subjectID: subject, on: day)
        focus = Focus(name: name, subjectID: study.session(id)?.subjectID, sessionID: id, chosenOn: day, isRecording: true)
        study.beginSpan(in: id, at: time)
    }

    private func endRecording(at time: Date) {
        guard focus.isRecording, let id = focus.sessionID else { return }
        study.extendSpan(in: id, to: time, saving: false)
        study.endSpan(in: id)
        focus.isRecording = false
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
        beginRecording()
        changed()
    }

    public func start(minutes: Int) {
        setDraft(seconds: minutes * 60)
        start()
    }

    public func togglePause() {
        if isRunning {
            tick()
            guard isRunning else { return }
            endRecording(at: clock())
            engine.pause(at: clock())
        } else if isPaused {
            engine.resume(at: clock())
            beginRecording()
        }
        changed()
    }

    public func add(minutes: Int) {
        engine.add(seconds: minutes * 60, at: clock())
        changed()
    }

    public func cancel() {
        if isRunning { endRecording(at: min(clock(), endsAt ?? clock())) }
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

    /// Keeps the date and time on screen right while no timer is running.
    public func refreshClock() {
        if !isRunning { now = clock() }
    }

    /// Call about once a second while a timer runs.
    public func tick() {
        now = clock()
        let end = endsAt
        guard engine.finishIfDue(at: now) else {
            if focus.isRecording, let id = focus.sessionID {
                ticks += 1
                study.extendSpan(in: id, to: now, saving: ticks % 60 == 0)
            }
            return
        }
        endRecording(at: end ?? now)
        if isPomodoro {
            sequence.advance(plan: settings.plan)
            if settings.startsNextRound { 
                engine.start(seconds: plannedSeconds, at: now)
                beginRecording()
            }
        }
        changed()
        onFinish?()
    }

    private func changed() {
        now = clock()
        save(engine, "engine")
        save(sequence, "sequence")
        save(focus, "focus")
        onChange?()
    }

    private func save(_ value: some Encodable, _ key: String) {
        defaults.set(try? JSONEncoder().encode(value), forKey: key)
    }
}
