import Foundation
import Testing
@testable import TallowCore

@Test(arguments: [
    ("25", 1500), (" 5 ", 300), ("1.5", 90), ("1,5", 90), ("25:30", 1530), ("1:30:00", 5400),
    ("90:00", 5400), ("1h 20m", 4800), ("1h20m", 4800), ("90s", 90), ("2 hours", 7200), ("1440", 86400),
])
func parsesTypedTimes(text: String, seconds: Int) {
    #expect(TimeText.parse(text) == seconds)
}

@Test(arguments: ["", "0", "-5", "abc", "5x", "1:", "1:75", "1:2:3:4", "1441", "h", "5m5m", "5m 5", "1e9",
                  "99999999999999999999", "99999999999999999999:00", "٣"])
func rejectsBadTimes(text: String) {
    #expect(TimeText.parse(text) == nil)
}

@Test func formatsRoundedUp() {
    #expect(TimeText.format(1500) == "25:00")
    #expect(TimeText.format(1499.2) == "25:00")
    #expect(TimeText.format(0.4) == "0:01")
    #expect(TimeText.format(0) == "0:00")
    #expect(TimeText.format(3661) == "1:01:01")
    #expect([0, 30, 60, 3600, 9659].map(TimeText.short) == ["0m", "<1m", "1m", "1h", "2h 40m"])
}

let t0 = Date(timeIntervalSince1970: 1_000_000)

@Test func pausingHoldsTheTime() {
    var e = TimerEngine()
    e.start(seconds: 60, at: t0)
    e.pause(at: t0 + 20)
    #expect(e.remaining(at: t0 + 500) == 40)
    let finished = e.finishIfDue(at: t0 + 500)
    #expect(!finished)
    e.resume(at: t0 + 500)
    #expect(e.remaining(at: t0 + 510) == 30)
}

@Test func finishesOnceEvenAfterSleep() {
    var e = TimerEngine()
    e.start(seconds: 60, at: t0)
    let results = [59.0, 9000, 9001].map { e.finishIfDue(at: t0 + $0) }
    #expect(results == [false, true, false])
    #expect(e.state == .finished)
}

@Test func addingTimeIsCapped() {
    var e = TimerEngine()
    e.add(seconds: 60, at: t0)
    #expect(e.state == .idle)
    e.start(seconds: 60, at: t0)
    e.add(seconds: 300, at: t0 + 30)
    #expect(e.remaining(at: t0 + 30) == 330)
    #expect(e.total == 360)
    e.add(seconds: 999_999, at: t0 + 30)
    #expect(e.remaining(at: t0 + 30) == 86400)
}

@Test func clockMovedBackNeverShowsMoreThanTheTotal() {
    var e = TimerEngine()
    e.start(seconds: 60, at: t0)
    #expect(e.remaining(at: t0 - 3600) == 60)
}

@Test func roundsReachALongBreakThenRestart() {
    var s = RoundSequence()
    let plan = PomodoroPlan()
    var seen: [Round] = []
    for _ in 0..<9 { seen.append(s.round); s.advance(plan: plan) }
    #expect(seen == [.focus, .shortBreak, .focus, .shortBreak, .focus, .shortBreak, .focus, .longBreak, .focus])
}

@MainActor final class Rig {
    var time = t0
    let defaults: UserDefaults
    lazy var model = AppModel(defaults: defaults, clock: { [unowned self] in time })
    init() {
        let name = "tallow-test-\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
    }
    func reopened() -> AppModel { AppModel(defaults: defaults, clock: { [unowned self] in time }) }
}

@MainActor @Test func presetStartsAndFinishCallsBackOnce() {
    let r = Rig()
    var rings = 0
    r.model.onFinish = { rings += 1 }
    r.model.start(minutes: 5)
    #expect(r.model.isRunning && r.model.remaining == 300)
    r.time += 301
    r.model.tick(); r.model.tick()
    #expect(rings == 1 && r.model.isFinished)
    r.model.start()
    #expect(r.model.remaining == 300)
}

@MainActor @Test func runningTimerSurvivesReopening() {
    let r = Rig()
    r.model.start(minutes: 10)
    r.time += 60
    #expect(r.reopened().remaining == 540)
    r.time += 6000
    #expect(r.reopened().engine.state == .idle)
}

@MainActor @Test func pomodoroAdvancesAndCanAutoStart() {
    let r = Rig()
    r.model.setMode(.pomodoro)
    r.model.start()
    r.time += 1500; r.model.tick()
    #expect(r.model.sequence.round == .shortBreak && r.model.isFinished)
    r.model.settings.startsNextRound = true
    r.model.start()
    r.time += 300; r.model.tick()
    #expect(r.model.sequence.round == .focus && r.model.isRunning && r.model.remaining == 1500)
}

@MainActor @Test func activeTimerIgnoresDraftAndModeChanges() {
    let r = Rig()
    r.model.start(minutes: 5)
    r.model.setDraft(seconds: 60)
    r.model.setMode(.pomodoro)
    r.model.start(minutes: 45)
    #expect(r.model.remaining == 300 && !r.model.isPomodoro)
}

@Test func presetsAreReadFromText() {
    var s = Settings()
    s.setPresets(from: "25, 5 5,0, 1441, 90")
    #expect(s.presets == [5, 25, 90])
    s.setPresets(from: "none")
    #expect(s.presets == [5, 25, 90])
    s.setPresets(from: "1,2,3,4,5,6,7,8,9,10")
    #expect(s.presets == [1, 2, 3, 4, 5, 6, 7, 8])
}
