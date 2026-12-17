import Foundation

public enum Round: String, Codable, Sendable {
    case focus, shortBreak, longBreak

    public var title: String {
        switch self {
        case .focus: "Focus"
        case .shortBreak: "Short break"
        case .longBreak: "Long break"
        }
    }
}

public struct PomodoroPlan: Codable, Equatable, Sendable {
    public var focus = 25
    public var shortBreak = 5
    public var longBreak = 15
    public var roundsPerSet = 4

    public init() {}

    public func minutes(for round: Round) -> Int {
        switch round {
        case .focus: focus
        case .shortBreak: shortBreak
        case .longBreak: longBreak
        }
    }
}

/// Where you are in a set of focus rounds and breaks.
public struct RoundSequence: Codable, Equatable, Sendable {
    public private(set) var round: Round = .focus
    public private(set) var focusDone = 0

    public init() {}

    /// The focus round you are in, or have just finished, counted from 1.
    public var number: Int { round == .focus ? focusDone + 1 : max(1, focusDone) }

    public mutating func advance(plan: PomodoroPlan) {
        switch round {
        case .focus:
            focusDone += 1
            round = focusDone >= plan.roundsPerSet ? .longBreak : .shortBreak
        case .shortBreak:
            round = .focus
        case .longBreak:
            self = RoundSequence()
        }
    }
}
