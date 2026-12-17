import Foundation

/// A countdown measured against the wall clock, so sleep doesn't stretch it.
public struct TimerEngine: Codable, Equatable, Sendable {
    public enum State: Codable, Equatable, Sendable {
        case idle
        case running(endsAt: Date)
        case paused(remaining: TimeInterval)
        case finished
    }

    public private(set) var state: State = .idle
    /// Full length of the current timer, including added time.
    public private(set) var total: TimeInterval = 0

    public init() {}

    public var isActive: Bool {
        switch state {
        case .running, .paused: true
        case .idle, .finished: false
        }
    }

    public func remaining(at now: Date) -> TimeInterval {
        switch state {
        case .idle, .finished: 0
        case .running(let end): min(total, max(0, end.timeIntervalSince(now)))
        case .paused(let left): left
        }
    }

    public mutating func start(seconds: Int, at now: Date) {
        guard seconds > 0 else { return }
        total = TimeInterval(min(seconds, TimeText.longest))
        state = .running(endsAt: now.addingTimeInterval(total))
    }

    public mutating func pause(at now: Date) {
        guard case .running = state else { return }
        let left = remaining(at: now)
        if left > 0 { state = .paused(remaining: left) }
    }

    public mutating func resume(at now: Date) {
        guard case .paused(let left) = state else { return }
        state = .running(endsAt: now.addingTimeInterval(left))
    }

    /// Adds time to an active timer, up to 24 hours left.
    public mutating func add(seconds: Int, at now: Date) {
        guard isActive else { return }
        let left = remaining(at: now)
        let extra = min(TimeInterval(seconds), TimeInterval(TimeText.longest) - left)
        guard extra > 0 else { return }
        total += extra
        switch state {
        case .running: state = .running(endsAt: now.addingTimeInterval(left + extra))
        case .paused: state = .paused(remaining: left + extra)
        case .idle, .finished: break
        }
    }

    public mutating func cancel() {
        state = .idle
        total = 0
    }

    /// Returns true exactly once, when a running timer reaches zero.
    public mutating func finishIfDue(at now: Date) -> Bool {
        guard case .running(let end) = state, now >= end else { return false }
        state = .finished
        return true
    }
}
