import Foundation
import Observation

/// A calendar day, independent of time zone once made.
public struct Day: Codable, Hashable, Comparable, Sendable {
    public let year, month, day: Int

    public init(_ date: Date, calendar: Calendar = .current) {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        (year, month, day) = (c.year!, c.month!, c.day!)
    }

    public static func < (a: Day, b: Day) -> Bool { (a.year, a.month, a.day) < (b.year, b.month, b.day) }

    public func start(_ calendar: Calendar = .current) -> Date {
        calendar.startOfDay(for: calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 12))!)
    }

    public func adding(_ days: Int, calendar: Calendar = .current) -> Day {
        Day(calendar.date(byAdding: .day, value: days, to: start(calendar))!, calendar: calendar)
    }

    /// Midnight to midnight, which is 23 or 25 hours when the clocks change.
    public func interval(_ calendar: Calendar = .current) -> DateInterval {
        DateInterval(start: start(calendar), end: adding(1, calendar: calendar).start(calendar))
    }
}

public enum SubjectColor: String, Codable, CaseIterable, Sendable {
    case blue, yellow, lilac, green, pink
}

public struct Subject: Codable, Identifiable, Hashable, Sendable {
    public let id: UUID
    public var name: String
    public var color: SubjectColor
}

public struct Span: Codable, Equatable, Sendable {
    public var start, end: Date

    public init(start: Date, end: Date) {
        self.start = start
        self.end = end
    }

    public var seconds: TimeInterval { end.timeIntervalSince(start) }

    public func clipped(to window: DateInterval) -> Span? {
        let s = max(start, window.start), e = min(end, window.end)
        return e > s ? Span(start: s, end: e) : nil
    }
}

/// Something to study: planned for a day, then filled with the time spent on it.
public struct StudySession: Codable, Identifiable, Equatable, Sendable {
    public let id: UUID
    public var name: String
    public var subjectID: UUID?
    public var day: Day
    public var done = false
    public var spans: [Span] = []

    public var title: String { name.isEmpty ? "Untitled" : name }
    public var seconds: TimeInterval { spans.reduce(0) { $0 + $1.seconds } }
}

@MainActor @Observable
public final class StudyStore {
    private struct File: Codable {
        var subjects: [Subject] = []
        var sessions: [StudySession] = []
    }

    public private(set) var subjects: [Subject]
    public private(set) var sessions: [StudySession]
    /// Set when the last save failed, so the dashboard can say so.
    public private(set) var saveFailed = false
    @ObservationIgnored private let url: URL?
    @ObservationIgnored public let calendar: Calendar

    /// With no file, everything stays in memory.
    public init(url: URL?, calendar: Calendar = .current) {
        self.url = url
        self.calendar = calendar
        var file = File()
        if let url, let data = try? Data(contentsOf: url) {
            if let read = try? JSONDecoder().decode(File.self, from: data) {
                file = read
            } else {
                // Keep a file we can't read instead of saving over it.
                let stamp = Int(Date().timeIntervalSince1970)
                try? FileManager.default.moveItem(at: url, to: url.deletingPathExtension().appendingPathExtension("unreadable-\(stamp).json"))
            }
        }
        subjects = file.subjects
        sessions = file.sessions
    }

    /// Someone else's study, for showing. Never saved.
    init(subjects: [Subject], sessions: [StudySession], calendar: Calendar) {
        url = nil
        self.calendar = calendar
        self.subjects = subjects
        self.sessions = sessions
    }

    public func save() {
        guard let url else { return }
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(File(subjects: subjects, sessions: sessions)).write(to: url, options: .atomic)
            saveFailed = false
        } catch {
            saveFailed = true
        }
    }

    // MARK: Reading

    public func session(_ id: UUID?) -> StudySession? { sessions.first { $0.id == id } }
    public func subject(_ id: UUID?) -> Subject? { subjects.first { $0.id == id } }

    /// Planned for the day, or studied during it.
    public func sessions(on day: Day) -> [StudySession] {
        let window = day.interval(calendar)
        return sessions.filter { s in s.day == day || s.spans.contains { $0.clipped(to: window) != nil } }
    }

    public func spans(of session: StudySession, on day: Day) -> [Span] {
        let window = day.interval(calendar)
        return session.spans.compactMap { $0.clipped(to: window) }
    }

    public func seconds(of session: StudySession, on day: Day) -> TimeInterval {
        spans(of: session, on: day).reduce(0) { $0 + $1.seconds }
    }

    public func seconds(on day: Day) -> TimeInterval {
        sessions(on: day).reduce(0) { $0 + seconds(of: $1, on: day) }
    }

    /// Seconds for each subject across some days. Time with no subject is under nil.
    public func totals(over days: [Day]) -> [UUID?: TimeInterval] {
        var totals: [UUID?: TimeInterval] = [:]
        for day in days {
            for s in sessions(on: day) { totals[subject(s.subjectID)?.id, default: 0] += seconds(of: s, on: day) }
        }
        return totals.filter { $0.value > 0 }
    }

    public func week(containing day: Day) -> [Day] {
        let first = calendar.dateInterval(of: .weekOfYear, for: day.start(calendar))!.start
        return (0..<7).map { Day(first, calendar: calendar).adding($0, calendar: calendar) }
    }

    // MARK: Subjects

    @discardableResult
    public func addSubject(_ name: String) -> Subject? {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return nil }
        if let same = subjects.first(where: { $0.name.lowercased() == name.lowercased() }) { return same }
        // The least used color, so the first five subjects all differ.
        let color = SubjectColor.allCases.min { a, b in
            subjects.count { $0.color == a } < subjects.count { $0.color == b }
        }!
        let subject = Subject(id: UUID(), name: name, color: color)
        subjects.append(subject)
        save()
        return subject
    }

    public func renameSubject(_ id: UUID, to name: String) {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, let i = subjects.firstIndex(where: { $0.id == id }) else { return }
        subjects[i].name = name
        save()
    }

    public func setColor(_ color: SubjectColor, of id: UUID) {
        guard let i = subjects.firstIndex(where: { $0.id == id }) else { return }
        subjects[i].color = color
        save()
    }

    /// Sessions keep their time and lose only the subject.
    public func deleteSubject(_ id: UUID) {
        subjects.removeAll { $0.id == id }
        for i in sessions.indices where sessions[i].subjectID == id { sessions[i].subjectID = nil }
        save()
    }

    // MARK: Sessions

    @discardableResult
    public func addSession(_ name: String, subjectID: UUID?, on day: Day) -> UUID {
        let session = StudySession(id: UUID(), name: name.trimmingCharacters(in: .whitespacesAndNewlines), subjectID: subjectID, day: day)
        sessions.append(session)
        save()
        return session.id
    }

    public func edit(_ id: UUID, _ change: (inout StudySession) -> Void) {
        guard let i = sessions.firstIndex(where: { $0.id == id }) else { return }
        change(&sessions[i])
        save()
    }

    public func deleteSession(_ id: UUID) {
        sessions.removeAll { $0.id == id }
        save()
    }

    // MARK: Recording

    func beginSpan(in id: UUID, at now: Date) {
        edit(id) { $0.spans.append(Span(start: now, end: now)) }
    }

    /// Moves the end of the latest span. Saves only when asked, as this runs every second.
    func extendSpan(in id: UUID, to now: Date, saving: Bool) {
        guard let i = sessions.firstIndex(where: { $0.id == id }), let last = sessions[i].spans.indices.last else { return }
        sessions[i].spans[last].end = max(sessions[i].spans[last].start, now)
        if saving { save() }
    }

    /// Drops an empty span, and an unnamed session that never reached a minute.
    func endSpan(in id: UUID) {
        guard let i = sessions.firstIndex(where: { $0.id == id }) else { return }
        sessions[i].spans.removeAll { $0.seconds < 1 }
        if sessions[i].name.isEmpty && sessions[i].seconds < 60 { sessions.remove(at: i) }
        save()
    }
}
