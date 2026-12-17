import Foundation

public enum AlarmSound: String, Codable, CaseIterable, Sendable {
    case nail, bell, woodblock, none

    public var title: String {
        switch self {
        case .nail: "Nail on dish"
        case .bell: "Small bell"
        case .woodblock: "Wood block"
        case .none: "No sound"
        }
    }
}

public enum Mode: String, Codable, CaseIterable, Sendable {
    case timer, pomodoro
}

public struct Settings: Codable, Equatable, Sendable {
    public static let mostPresets = 8

    public var presets = [5, 10, 15, 25, 45, 60]
    public var plan = PomodoroPlan()
    public var startsNextRound = false
    public var sound = AlarmSound.nail
    public var volume = 0.8
    public var showsTimeInMenuBar = true
    public var showsFloating = false
    public var mode = Mode.timer
    public var lastSeconds = 25 * 60
    /// Minutes of study that fill a day on the calendar.
    public var dailyGoal = 180

    public init() {}

    /// Settings saved by an older version lack newer keys, which then keep their defaults.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func read<T: Decodable>(_ key: CodingKeys, _ value: inout T) { value = (try? c.decode(T.self, forKey: key)) ?? value }
        read(.presets, &presets); read(.plan, &plan); read(.startsNextRound, &startsNextRound)
        read(.sound, &sound); read(.volume, &volume); read(.showsTimeInMenuBar, &showsTimeInMenuBar)
        read(.showsFloating, &showsFloating); read(.mode, &mode); read(.lastSeconds, &lastSeconds)
        read(.dailyGoal, &dailyGoal)
    }

    /// Reads minutes separated by commas or spaces. Keeps the old presets if nothing in the text is usable.
    public mutating func setPresets(from text: String) {
        let minutes = text.split { !("0"..."9").contains($0) }.compactMap { Int($0) }.filter { (1...1440).contains($0) }
        guard !minutes.isEmpty else { return }
        var seen = Set<Int>()
        presets = minutes.filter { seen.insert($0).inserted }.prefix(Self.mostPresets).sorted()
    }
}
