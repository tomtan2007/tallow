import Foundation
import Testing
@testable import TallowCore

@MainActor final class StudyRig {
    var time: Date
    let defaults: UserDefaults
    let file: URL
    let calendar: Calendar
    private(set) var model: AppModel!
    var study: StudyStore { model.study }

    init() {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "America/Detroit")!
        calendar = c
        time = c.date(from: DateComponents(year: 2026, month: 3, day: 10, hour: 14))!
        let name = "tallow-study-\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: name)!
        file = FileManager.default.temporaryDirectory.appendingPathComponent("\(name)/study.json")
        open()
    }
    func open() {
        model = AppModel(defaults: defaults, study: StudyStore(url: file, calendar: calendar), clock: { [unowned self] in time })
    }
    func pass(_ seconds: TimeInterval) { time += seconds; model.tick() }
    var today: Day { Day(time, calendar: calendar) }
}

@MainActor @Test func pausesAreNotCountedAsStudy() {
    let r = StudyRig()
    r.model.setFocusName("Read chapter 4")
    r.model.start(minutes: 25)
    r.pass(600); r.model.togglePause()
    r.pass(900); r.model.togglePause()
    r.pass(300); r.model.cancel()
    #expect(r.study.sessions.count == 1)
    #expect(r.study.sessions[0].spans.count == 2)
    #expect(r.study.seconds(on: r.today) == 900)
}

@MainActor @Test func timeStopsAtTheEndEvenIfTheMacSlept() {
    let r = StudyRig()
    r.model.setFocusName("Essay")
    r.model.start(minutes: 10)
    r.pass(7200)
    #expect(r.model.isFinished && r.study.sessions[0].seconds == 600)
}

@MainActor @Test func pausingOverdueTimerFinishesIt() {
    let r = StudyRig()
    r.model.setFocusName("Essay")
    r.model.start(minutes: 10)
    r.time += 700
    r.model.togglePause()
    #expect(r.model.isFinished && r.study.sessions[0].seconds == 600)
}

@MainActor @Test func sameNameContinuesTheSessionThatDayOnly() {
    let r = StudyRig()
    for _ in 0..<2 {
        r.model.setFocusName("x"); r.model.setFocusName("Flashcards")
        r.model.start(minutes: 5); r.pass(301)
    }
    #expect(r.study.sessions.count == 1 && r.study.sessions[0].seconds == 600)
    r.time += 86400
    r.model.start(minutes: 5); r.pass(301)
    #expect(r.study.sessions.count == 2 && r.study.sessions[1].day == r.today)
}

@MainActor @Test func breaksAreNotRecorded() {
    let r = StudyRig()
    r.model.setMode(.pomodoro)
    r.model.settings.startsNextRound = true
    r.model.setFocusName("Physics set")
    r.model.start()
    r.pass(1500)
    #expect(r.model.isBreak && r.model.activeSession == nil)
    r.pass(300)
    #expect(!r.model.isBreak && r.model.activeSession != nil)
    r.pass(60)
    #expect(r.study.sessions.count == 1 && r.study.seconds(on: r.today) == 1560)
}

@MainActor @Test func startingASessionDuringABreakGoesToFocus() {
    let r = StudyRig()
    let id = r.study.addSession("Lab report", subjectID: nil, on: r.today)
    r.model.setMode(.pomodoro)
    r.model.skipRound()
    r.model.start(session: id)
    #expect(r.model.sequence.round == .focus && r.model.activeSession?.id == id)
}

@MainActor @Test func lateNightTimeIsSplitAtMidnight() {
    let r = StudyRig()
    r.time = r.calendar.date(from: DateComponents(year: 2026, month: 3, day: 10, hour: 23, minute: 30))!
    let first = r.today
    r.model.setFocusName("Cram")
    r.model.start(minutes: 60); r.pass(3600)
    #expect(r.study.seconds(on: first) == 1800 && r.study.seconds(on: first.adding(1, calendar: r.calendar)) == 1800)
    #expect(r.study.sessions(on: first.adding(1, calendar: r.calendar)).count == 1)
}

@MainActor @Test func clockChangeDaysHaveTheRightLength() {
    let r = StudyRig()
    let spring = Day(r.calendar.date(from: DateComponents(year: 2026, month: 3, day: 8, hour: 9))!, calendar: r.calendar)
    #expect(spring.interval(r.calendar).duration == 23 * 3600)
    #expect(spring.adding(1, calendar: r.calendar).day == 9)
}

@MainActor @Test func studyTimeSurvivesQuitting() {
    let r = StudyRig()
    r.model.setFocusName("Thesis")
    r.model.start(minutes: 60)
    r.pass(60)
    r.time += 600; r.open()
    #expect(r.model.isRunning && r.study.sessions[0].seconds == 660)
    r.pass(60)
    #expect(r.study.sessions[0].seconds == 720)
    r.time += 9000; r.open()
    #expect(!r.model.engine.isActive && r.study.sessions[0].seconds == 3600)
}

@MainActor @Test func shortUnnamedTimersLeaveNothingBehind() {
    let r = StudyRig()
    r.model.start(minutes: 5); r.pass(30); r.model.cancel()
    #expect(r.study.sessions.isEmpty)
    r.model.start(minutes: 5); r.pass(90); r.model.cancel()
    #expect(r.study.sessions.map(\.title) == ["Untitled"])
}

@MainActor @Test func deletingWhileRecordingIsSafe() {
    let r = StudyRig()
    r.model.setFocusName("Oops")
    r.model.start(minutes: 5); r.pass(60)
    r.study.deleteSession(r.study.sessions[0].id)
    r.pass(60); r.model.togglePause(); r.model.togglePause(); r.pass(60)
    #expect(r.study.sessions.count == 1 && r.study.sessions[0].seconds == 60)
}

@MainActor @Test func subjectsTotalAndDelete() {
    let r = StudyRig()
    let bio = r.study.addSubject(" Biology ")!, again = r.study.addSubject("biology")!
    #expect(bio == again && r.study.addSubject("  ") == nil)
    let colors = Set([bio] + ["a", "b", "c", "d"].map { r.study.addSubject($0)! }.map { $0 }).count
    #expect(colors == 5 && Set(r.study.subjects.map(\.color)).count == 5)
    r.model.setFocusSubject(bio.id); r.model.setFocusName("Cells")
    r.model.start(minutes: 5); r.pass(300)
    let week = r.study.week(containing: r.today)
    #expect(week.count == 7 && week.contains(r.today) && r.study.totals(over: week) == [bio.id: 300])
    r.study.deleteSubject(bio.id)
    #expect(r.study.totals(over: week) == [nil: 300])
}

@MainActor @Test func anUnreadableFileIsKept() throws {
    let r = StudyRig()
    let folder = r.file.deletingLastPathComponent()
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    try Data("not json".utf8).write(to: r.file)
    r.open()
    r.study.addSession("New", subjectID: nil, on: r.today)
    let names = try FileManager.default.contentsOfDirectory(atPath: folder.path)
    #expect(names.count == 2 && names.contains { $0.contains("unreadable") })
}

@MainActor @Test func theDayMovesOnWithoutATimer() {
    let r = StudyRig()
    let first = r.model.today
    r.time += 86400
    r.model.refreshClock()
    #expect(r.model.today == first.adding(1, calendar: r.calendar))
}

@Test func olderSettingsKeepTheirValues() throws {
    let old = Data(#"{"presets":[7],"volume":0.3,"mode":"pomodoro"}"#.utf8)
    let s = try JSONDecoder().decode(Settings.self, from: old)
    #expect(s.presets == [7] && s.volume == 0.3 && s.mode == .pomodoro && s.dailyGoal == 180)
}
