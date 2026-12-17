import SwiftUI
import TallowCore

struct DashboardView: View {
    enum Page { case day, week, friends }

    let model: AppModel
    /// Nil when this build has no server, which hides the friends page.
    let account: Account?
    let signIn: () -> Void
    let allowNotifications: () async -> Bool
    @State private var day: Day
    @State private var page: Page

    init(model: AppModel, account: Account? = nil, page: Page = .day, signIn: @escaping () -> Void = {}, allowNotifications: @escaping () async -> Bool = { false }) {
        self.model = model
        self.account = account
        self.signIn = signIn
        self.allowNotifications = allowNotifications
        _day = State(initialValue: model.today)
        _page = State(initialValue: page)
    }

    private var showsWeek: Bool { page == .week }

    private var study: StudyStore { model.study }

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            VStack(alignment: .leading, spacing: 28) {
                MonthView(model: model, selected: day) { day = $0; page = .day }
                SubjectList(study: study, week: study.week(containing: day))
                    .frame(maxHeight: .infinity, alignment: .top)
                UpdateNote().padding(.bottom, 24)
            }
            .frame(width: 252, alignment: .leading)
            .padding(.leading, 28).padding(.trailing, 36)
            VStack(alignment: .leading, spacing: 0) {
                header
                if study.saveFailed {
                    Text("Your latest study time couldn’t be saved. Check that your disk isn’t full.")
                        .padding(.top, 12)
                }
                if page == .friends, let account {
                    FriendsView(model: model, account: account, signIn: signIn, allowNotifications: allowNotifications)
                } else if showsWeek {
                    WeekView(model: model, days: study.week(containing: day)) { day = $0; page = .day }
                } else {
                    DayView(model: model, day: day).id(day)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.trailing, 32)
        }
        .padding(.top, 44)
        .frame(minWidth: 860, maxWidth: .infinity, minHeight: 560, maxHeight: .infinity, alignment: .topLeading)
        .foregroundStyle(Theme.ink)
        .tint(Theme.ink)
        .background(Theme.paper)
        .ignoresSafeArea()
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline, spacing: 2) {
            Text(title).font(.title3.weight(.semibold)).lineLimit(1)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 12)
            if page != .friends { arrows }
            pageButton("Day", .day).padding(.leading, 8)
            pageButton("Week", .week)
            if account != nil { pageButton("Friends", .friends) }
        }
        .padding(.trailing, -7)
    }

    @ViewBuilder private var arrows: some View {
        if day != model.today { Button("Today") { day = model.today }.buttonStyle(QuietButtonStyle()) }
        Button { move(-1) } label: { Image(systemName: "chevron.left") }
            .buttonStyle(QuietButtonStyle()).keyboardShortcut("[", modifiers: .command)
            .help(showsWeek ? "Previous week" : "Previous day").accessibilityLabel(showsWeek ? "Previous week" : "Previous day")
        Button { move(1) } label: { Image(systemName: "chevron.right") }
            .buttonStyle(QuietButtonStyle()).keyboardShortcut("]", modifiers: .command)
            .help(showsWeek ? "Next week" : "Next day").accessibilityLabel(showsWeek ? "Next week" : "Next day")
    }

    private func pageButton(_ name: String, _ to: Page) -> some View {
        Button(name) { page = to }
            .buttonStyle(QuietButtonStyle(on: page == to))
            .fontWeight(page == to ? .semibold : .regular)
            .accessibilityAddTraits(page == to ? .isSelected : [])
    }

    private var title: String {
        if page == .friends { return "Friends" }
        guard showsWeek else { return day.start().formatted(.dateTime.weekday(.wide).month(.wide).day()) }
        let week = study.week(containing: day)
        return (week[0].start()..<week[6].start()).formatted(.interval.month(.wide).day())
    }

    private func move(_ by: Int) { day = day.adding(showsWeek ? by * 7 : by) }
}

// MARK: Month

/// Each day is a pill that fills toward the daily goal.
private struct MonthView: View {
    let model: AppModel
    let selected: Day
    let pick: (Day) -> Void
    @State private var month: Day

    init(model: AppModel, selected: Day, pick: @escaping (Day) -> Void) {
        self.model = model
        self.selected = selected
        self.pick = pick
        _month = State(initialValue: selected)
    }

    private var calendar: Calendar { model.study.calendar }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 0) {
                Text(month.start().formatted(.dateTime.month(.wide).year())).font(.body.weight(.semibold))
                Spacer()
                Button { turn(-1) } label: { Image(systemName: "chevron.left") }.buttonStyle(QuietButtonStyle()).accessibilityLabel("Previous month")
                Button { turn(1) } label: { Image(systemName: "chevron.right") }.buttonStyle(QuietButtonStyle()).accessibilityLabel("Next month")
            }
            .padding(.trailing, -7)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: 7), spacing: 6) {
                ForEach(Array(weekdays.enumerated()), id: \.offset) { _, name in
                    Text(name).font(.system(size: 11)).foregroundStyle(Theme.quiet).accessibilityHidden(true)
                }
                ForEach(Array(cells.enumerated()), id: \.offset) { _, day in
                    if let day { cell(day) } else { Color.clear.frame(height: 1) }
                }
            }
        }
        .onChange(of: selected) { _, day in month = day }
    }

    private var weekdays: [String] {
        let names = calendar.veryShortStandaloneWeekdaySymbols, first = calendar.firstWeekday - 1
        return Array(names[first...] + names[..<first])
    }

    private var cells: [Day?] {
        let span = calendar.dateInterval(of: .month, for: month.start())!
        let blanks = (calendar.component(.weekday, from: span.start) - calendar.firstWeekday + 7) % 7
        let count = calendar.range(of: .day, in: .month, for: span.start)!.count
        let first = Day(span.start, calendar: calendar)
        return Array(repeating: nil, count: blanks) + (0..<count).map { first.adding($0) }
    }

    private func turn(_ by: Int) {
        let first = calendar.dateInterval(of: .month, for: month.start())!.start
        month = Day(calendar.date(byAdding: .month, value: by, to: first)!, calendar: calendar)
    }

    private func cell(_ day: Day) -> some View {
        let seconds = model.study.seconds(on: day), isSelected = day == selected
        return Button { pick(day) } label: {
            VStack(spacing: 3) {
                DayPill(study: model.study, day: day, goal: TimeInterval(model.settings.dailyGoal * 60), today: model.today)
                    .frame(width: 14, height: 24)
                Text("\(day.day)")
                    .font(.system(size: 11, weight: day == model.today ? .bold : .regular).monospacedDigit())
                    .foregroundStyle(isSelected ? Theme.paper : day > model.today ? Theme.quiet : Theme.ink)
                    .frame(width: 22, height: 16)
                    .background(isSelected ? Theme.ink : .clear, in: Capsule())
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("\(TimeText.short(seconds)) studied")
        .accessibilityLabel("\(day.start().formatted(.dateTime.weekday(.wide).month(.wide).day())), \(TimeText.short(seconds)) studied")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

private struct DayPill: View {
    let study: StudyStore
    let day: Day
    let goal: TimeInterval
    let today: Day

    var body: some View {
        let totals = study.totals(over: [day]), all = totals.values.reduce(0, +)
        let order = study.subjects.map { Optional($0.id) } + [nil]
        GeometryReader { geo in
            let gaps = CGFloat(max(0, totals.count - 1)), scale = (geo.size.height - gaps) / max(goal, all)
            ZStack(alignment: .bottom) {
                day > today ? Theme.track.opacity(0.55) : Theme.track
                VStack(spacing: 1) {
                    ForEach(order.reversed(), id: \.self) { id in
                        if let seconds = totals[id] { study.subject(id).fill.frame(height: seconds * scale) }
                    }
                }
            }
            .clipShape(Capsule())
        }
    }
}

// MARK: Subjects

private struct SubjectList: View {
    let study: StudyStore
    let week: [Day]
    @State private var newName = ""

    var body: some View {
        let totals = study.totals(over: week)
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("Subjects").font(.body.weight(.semibold))
                Spacer()
                if !study.subjects.isEmpty { Text("Week").foregroundStyle(Theme.quiet) }
            }
            .padding(.bottom, 4)
            ScrollView {
                VStack(spacing: 2) {
                    ForEach(study.subjects) { subject in
                        HStack(spacing: 6) {
                            Menu {
                                ForEach(SubjectColor.allCases, id: \.self) { color in
                                    Button { study.setColor(color, of: subject.id) } label: {
                                        Label { Text(color.rawValue.capitalized) } icon: { Swatch.image(color) }
                                    }
                                }
                            } label: { Swatch.image(subject.color) }
                                .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
                                .frame(width: 18, height: 26)
                                .help("Change color").accessibilityLabel("Color of \(subject.name)")
                            NameField(name: subject.name, prompt: "Subject") { study.renameSubject(subject.id, to: $0) }
                            Text(TimeText.short(totals[subject.id] ?? 0)).monospacedDigit().foregroundStyle(Theme.quiet)
                        }
                        .contextMenu { Button("Delete Subject", role: .destructive) { study.deleteSubject(subject.id) } }
                    }
                    HStack(spacing: 6) {
                        Image(systemName: "plus").foregroundStyle(Theme.quiet).frame(width: 18, height: 26)
                        TextField("New subject", text: $newName, prompt: Text("Add a subject").foregroundStyle(Theme.quiet))
                            .textFieldStyle(.plain)
                            .onSubmit { study.addSubject(newName); newName = "" }
                    }
                }
            }
            .scrollBounceBehavior(.basedOnSize)
        }
    }
}

/// Text that can be edited in place. Saves on Return or when you click away.
struct NameField: View {
    let name: String
    let prompt: String
    var faded = false
    let save: (String) -> Void
    @State private var text = ""
    @FocusState private var editing: Bool

    var body: some View {
        TextField(prompt, text: $text, prompt: Text(prompt).foregroundStyle(Theme.quiet))
            .textFieldStyle(.plain)
            .foregroundStyle(faded && !editing ? Theme.quiet : Theme.ink)
            .focused($editing)
            .onSubmit { editing = false }
            .onChange(of: name, initial: true) { if !editing { text = name } }
            .onChange(of: editing) { _, now in
                guard !now else { return }
                if text != name { save(text) }
                text = name
            }
    }
}

// MARK: Day

private struct DayView: View {
    let model: AppModel
    let day: Day
    @State private var newName = ""
    @State private var newSubject: UUID?
    @State private var deleting: StudySession?
    @State private var detail: String?
    @FocusState private var adding: Bool

    private var study: StudyStore { model.study }

    var body: some View {
        let sessions = study.sessions(on: day)
        VStack(alignment: .leading, spacing: 0) {
            Total(seconds: study.seconds(on: day), note: detail ?? summary(sessions))
            VStack(spacing: 0) {
                let hours = Hours([day], study: study)
                HourGrid(hours: hours, day: day, calendar: study.calendar)
                Timeline(study: model.study, today: model.today, now: model.now, day: day, hours: hours, thickness: 28, detail: $detail)
            }
            .frame(height: HourGrid.labelHeight + 48)
            .padding(.top, 30)
            HStack(spacing: Mark.gap) {
                SubjectMenu(study: study, selected: newSubject) { newSubject = $0 }
                TextField("New session", text: $newName, prompt: Text("Add a session").foregroundStyle(Theme.quiet))
                    .textFieldStyle(.plain).focused($adding).onSubmit(add)
                if !newName.isEmpty { Button("Add", action: add).buttonStyle(QuietButtonStyle(on: true)) }
            }
            .frame(height: 40)
            .overlay(alignment: .bottom) { (adding ? Theme.ink : Theme.line).frame(height: 1) }
            .padding(.top, 24)
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    if sessions.isEmpty {
                        Text(day < model.today ? "Nothing was recorded this day." : "Add what you want to study, then press play to time it.")
                            .foregroundStyle(Theme.quiet).padding(.top, 4)
                    }
                    ForEach(study.subjects.map(Optional.some) + [nil], id: \.?.id) { subject in
                        let group = sessions.filter { study.subject($0.subjectID)?.id == subject?.id }
                        if !group.isEmpty { SubjectSection(model: model, day: day, subject: subject, sessions: group) { deleting = $0 } }
                    }
                }
                .padding(.vertical, 20).padding(.horizontal, 8)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, -8)
        }
        .confirmationDialog("Delete “\(deleting?.title ?? "")”?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                            presenting: deleting) { session in
            Button("Delete", role: .destructive) { study.deleteSession(session.id) }
        } message: { session in
            Text("This also deletes its \(TimeText.short(session.seconds)) of recorded time.")
        }
    }

    private func summary(_ sessions: [StudySession]) -> String {
        let spans = sessions.flatMap { study.spans(of: $0, on: day) }
        let goal = TimeText.short(TimeInterval(model.settings.dailyGoal * 60))
        guard let first = spans.map(\.start).min(), let last = spans.map(\.end).max() else { return "Goal \(goal)" }
        let from = first.formatted(date: .omitted, time: .shortened)
        let now = model.isRunning && model.activeSession != nil && day == model.today
        return "Goal \(goal), " + (now ? "studying since \(from)" : "studied from \(from) to \(last.formatted(date: .omitted, time: .shortened))")
    }

    private func add() {
        guard !newName.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        study.addSession(newName, subjectID: study.subject(newSubject)?.id, on: day)
        newName = ""
        adding = true
    }
}

/// Pills and circles share one column, so every name starts on the same line.
private enum Mark {
    static let width: CGFloat = 18
    static let gap: CGFloat = 12
}

/// A subject and its sessions, with a way to add another in place.
private struct SubjectSection: View {
    let model: AppModel
    let day: Day
    let subject: Subject?
    let sessions: [StudySession]
    let delete: (StudySession) -> Void
    @State private var isAdding = false
    @State private var newName = ""
    @FocusState private var typing: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: Mark.gap) {
                Swatch.image(subject?.color).frame(width: Mark.width).accessibilityHidden(true)
                Text(subject.label).font(.body.weight(.semibold)).accessibilityAddTraits(.isHeader)
                Button { isAdding = true; typing = true } label: { Image(systemName: "plus") }
                    .buttonStyle(QuietButtonStyle(rest: Theme.faint))
                    .padding(.leading, -8)
                    .help("Add to \(subject.label)").accessibilityLabel("Add to \(subject.label)")
            }
            .frame(height: 30)
            ForEach(sessions) { SessionRow(model: model, day: day, session: $0, subject: subject, delete: delete) }
            if isAdding {
                HStack(spacing: Mark.gap) {
                    Circle().strokeBorder(Theme.faint, lineWidth: 1.25).frame(width: Mark.width, height: Mark.width).accessibilityHidden(true)
                    TextField("New session in \(subject.label)", text: $newName, prompt: Text("Name this session").foregroundStyle(Theme.quiet))
                        .textFieldStyle(.plain).focused($typing)
                        // Stays open, so several can be added in a row.
                        .onSubmit { if save() { typing = true } else { isAdding = false } }
                        .onExitCommand { newName = ""; isAdding = false }
                        .onAppear { typing = true }
                        .onChange(of: typing) { _, now in if !now { save(); isAdding = false } }
                }
                .frame(height: SessionRow.height)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @discardableResult private func save() -> Bool {
        guard !newName.trimmingCharacters(in: .whitespaces).isEmpty else { return false }
        model.study.addSession(newName, subjectID: subject?.id, on: day)
        newName = ""
        return true
    }
}

/// One session: done or not, its name, and its time. While it is being timed, the row itself is the timer's bar.
private struct SessionRow: View {
    static let height: CGFloat = 34
    let model: AppModel
    let day: Day
    let session: StudySession
    let subject: Subject?
    let delete: (StudySession) -> Void
    @State private var hovering = false

    private var active: Bool { model.activeSession?.id == session.id }
    private var canStart: Bool { !model.engine.isActive }

    var body: some View {
        let seconds = model.study.seconds(of: session, on: day)
        HStack(spacing: Mark.gap) {
            Button { model.study.edit(session.id) { $0.done.toggle() } } label: {
                ZStack {
                    if session.done {
                        Circle().fill(subject.fill)
                        Image(systemName: "checkmark").font(.system(size: 9, weight: .bold))
                    } else {
                        Circle().strokeBorder(active || hovering ? Theme.ink : Theme.faint, lineWidth: 1.25)
                    }
                }
                .frame(width: Mark.width, height: Mark.width).frame(height: Self.height).contentShape(Rectangle().inset(by: -6))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(session.done ? "Mark \(session.title) not done" : "Mark \(session.title) done")
            NameField(name: session.name, prompt: "Untitled", faded: session.done) { name in
                model.edit(session: session.id) { $0.name = name.trimmingCharacters(in: .whitespaces) }
            }
            if active {
                Button { model.cancel() } label: { Image(systemName: "stop.fill") }
                    .buttonStyle(QuietButtonStyle(on: true)).padding(.trailing, -6)
                    .help("Stop and keep the time so far").accessibilityLabel("Stop")
                Text("\(TimeText.format(model.remaining)) left").monospacedDigit().fixedSize()
                    .opacity(model.isPaused ? 0.65 : 1)
                    .help("\(TimeText.short(seconds)) so far")
            } else if seconds > 0 {
                Text(TimeText.short(seconds)).monospacedDigit().foregroundStyle(Theme.quiet).fixedSize()
            }
            // Always in the same place, so one spot starts, pauses and resumes. Empty while another session runs.
            Button { if active { model.togglePause() } else { model.start(session: session.id) } } label: {
                Image(systemName: active && model.isRunning ? "pause.fill" : "play.fill")
            }
            .buttonStyle(QuietButtonStyle(on: active, rest: Theme.faint))
            .disabled(!active && !canStart).opacity(active || canStart ? 1 : 0)
            .help(active ? (model.isRunning ? "Pause" : "Resume") : "Start timing")
            .accessibilityLabel(active ? (model.isRunning ? "Pause" : "Resume") : "Start timing \(session.title)")
            .padding(.leading, -4).padding(.trailing, -4)
        }
        .frame(height: Self.height)
        .padding(.horizontal, 8)
        .background { background.clipShape(RoundedRectangle(cornerRadius: 8)) }
        .padding(.horizontal, -8)
        .animation(.easeOut(duration: 0.15), value: hovering)
        .animation(.easeOut(duration: 0.15), value: session.done)
        .animation(.easeOut(duration: 0.2), value: active)
        .onHover { hovering = $0 }
        .contextMenu {
            if canStart { Button("Start Timing") { model.start(session: session.id) } }
            Menu("Subject") {
                ForEach(model.study.subjects) { s in Button(s.name) { model.edit(session: session.id) { $0.subjectID = s.id } } }
                Button("No Subject") { model.edit(session: session.id) { $0.subjectID = nil } }
            }
            if session.day < model.today && !session.done {
                Button("Move to Today") { model.study.edit(session.id) { $0.day = model.today } }
            }
            Button("Delete", role: .destructive) {
                if session.seconds > 0 { delete(session) } else { model.study.deleteSession(session.id) }
            }
        }
    }

    @ViewBuilder private var background: some View {
        if active {
            GeometryReader { geo in
                let left = model.engine.total > 0 ? max(0, min(1, model.remaining / model.engine.total)) : 0
                ZStack(alignment: .leading) {
                    subject.fill.opacity(0.28)
                    subject.fill.opacity(0.5).frame(width: geo.size.width * left)
                }
            }
        } else {
            Theme.ink.opacity(hovering ? 0.03 : 0)
        }
    }
}

// MARK: Timeline

/// The hours a timeline covers: 6 AM to midnight, or the whole day if any of it was studied before 6.
struct Hours: Equatable {
    let first: Int

    @MainActor init(_ days: [Day], study: StudyStore) {
        let early = days.contains { day in
            let six = Hours.date(6, on: day, study.calendar)
            return study.sessions(on: day).contains { s in study.spans(of: s, on: day).contains { $0.start < six } }
        }
        first = early ? 0 : 6
    }

    var marks: [Int] { Array(stride(from: first, through: 24, by: first == 0 ? 6 : 3)) }

    static func date(_ hour: Int, on day: Day, _ calendar: Calendar) -> Date {
        hour == 24 ? day.interval(calendar).end : calendar.date(bySettingHour: hour, minute: 0, second: 0, of: day.start(calendar))!
    }

    func window(_ day: Day, _ calendar: Calendar) -> DateInterval {
        DateInterval(start: Hours.date(first, on: day, calendar), end: day.interval(calendar).end)
    }

    /// Where an hour falls, from 0 to 1.
    func position(_ hour: Int) -> CGFloat { CGFloat(hour - first) / CGFloat(24 - first) }
}

/// The hours, above every lane that shares them.
struct HourGrid: View {
    let hours: Hours
    let day: Day
    let calendar: Calendar
    static let labelHeight: CGFloat = 22

    var body: some View {
        GeometryReader { geo in
            ForEach(hours.marks, id: \.self) { hour in
                let x = geo.size.width * hours.position(hour), isFirst = hour == hours.first, isLast = hour == 24
                // The ends line up with the lane's ends; the rest are centered on their hour.
                Text(Hours.date(hour, on: day, calendar).formatted(.dateTime.hour()))
                    .font(.system(size: 11)).foregroundStyle(Theme.quiet).fixedSize()
                    .frame(width: 60, alignment: isFirst ? .leading : isLast ? .trailing : .center)
                    .offset(x: isFirst ? 0 : isLast ? x - 60 : x - 30)
            }
        }
        .frame(height: Self.labelHeight)
        .accessibilityHidden(true)
    }
}

/// When you studied on one day. Reports what is under the pointer.
struct Timeline: View {
    let study: StudyStore
    let today: Day
    let now: Date
    let day: Day
    let hours: Hours
    let thickness: CGFloat
    @Binding var detail: String?
    @State private var lit: Int?

    private struct Block: Identifiable {
        let id: Int
        let session: StudySession
        let span: Span
    }

    private var blocks: [Block] {
        let all = study.sessions(on: day).flatMap { s in study.spans(of: s, on: day).map { (s, $0) } }
        return all.enumerated().map { Block(id: $0.offset, session: $0.element.0, span: $0.element.1) }
    }

    var body: some View {
        let window = hours.window(day, study.calendar), blocks = blocks
        GeometryReader { geo in
            let perSecond = geo.size.width / window.duration, middle = geo.size.height / 2
            ZStack(alignment: .topLeading) {
                // The lane: a whole day, notched at the hours above it. Fainter for a day still to come.
                Theme.track.opacity(day > today ? 0.4 : 0.8)
                    .overlay(alignment: .topLeading) {
                        ForEach(hours.marks.dropFirst().dropLast(), id: \.self) { hour in
                            Theme.paper.frame(width: 1.5).offset(x: geo.size.width * hours.position(hour) - 0.75)
                        }
                    }
                    .frame(height: thickness).clipShape(RoundedRectangle(cornerRadius: 6)).offset(y: middle - thickness / 2)
                ForEach(blocks) { block in
                    let subject = study.subject(block.session.subjectID)
                    let width = max(4, block.span.seconds * perSecond - 1)
                    RoundedRectangle(cornerRadius: min(6, width / 2)).fill(subject.fill)
                        .overlay(RoundedRectangle(cornerRadius: min(6, width / 2)).strokeBorder(subject.edge, lineWidth: lit == block.id ? 1.5 : 0))
                        .frame(width: width, height: thickness)
                        .offset(x: block.span.start.timeIntervalSince(window.start) * perSecond, y: middle - thickness / 2)
                }
                if day == today, window.contains(now) {
                    let x = now.timeIntervalSince(window.start) * perSecond
                    Capsule().fill(Theme.ink).frame(width: 1.5, height: thickness + 10).offset(x: x - 0.75, y: middle - thickness / 2 - 5)
                    Circle().fill(Theme.ink).frame(width: 5, height: 5).offset(x: x - 2.5, y: middle - thickness / 2 - 8)
                }
            }
            .frame(width: geo.size.width, height: geo.size.height, alignment: .topLeading)
            .contentShape(Rectangle())
            .onContinuousHover { phase in
                var found: Block?
                if case .active(let p) = phase {
                    let time = window.start + p.x / perSecond
                    let near = blocks.min { distance($0, time) < distance($1, time) }
                    if let near, distance(near, time) * perSecond <= 6 { found = near }
                }
                guard found?.id != lit else { return }
                lit = found?.id
                detail = found.map(describe)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Study times, \(day.start().formatted(.dateTime.weekday(.wide).month(.wide).day()))")
        .accessibilityValue(blocks.isEmpty ? "None" : blocks.map(describe).joined(separator: ". "))
    }

    private func distance(_ b: Block, _ t: Date) -> TimeInterval {
        max(b.span.start.timeIntervalSince(t), t.timeIntervalSince(b.span.end), 0)
    }

    private func describe(_ b: Block) -> String {
        let time = (b.span.start..<max(b.span.end, b.span.start + 1)).formatted(date: .omitted, time: .shortened)
        return "\(b.session.title), \(time), \(TimeText.short(b.span.seconds))"
    }
}

/// The one large figure on the page, with a line that explains it.
private struct Total: View {
    let seconds: TimeInterval
    let note: String

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(TimeText.short(seconds)).font(.system(size: 44, weight: .light))
            Text(note).foregroundStyle(Theme.quiet).lineLimit(1)
        }
        .padding(.top, 14)
    }
}

// MARK: Week

private struct WeekView: View {
    let model: AppModel
    let days: [Day]
    let pick: (Day) -> Void
    @State private var detail: String?
    @State private var hovered: Day?

    private let labelWidth: CGFloat = 76, totalWidth: CGFloat = 76, rowHeight: CGFloat = 44

    var body: some View {
        let study = model.study, hours = Hours(days, study: study)
        let all = days.reduce(0) { $0 + study.seconds(on: $1) }
        let studied = days.count { study.seconds(on: $0) > 0 }
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Total(seconds: all, note: detail ?? (studied == 0 ? "No study time this week"
                    : "\(TimeText.short(all / Double(studied))) a day over \(studied) \(studied == 1 ? "day" : "days")"))
                HourGrid(hours: hours, day: days[0], calendar: study.calendar)
                    .padding(.leading, labelWidth).padding(.trailing, totalWidth)
                    .padding(.top, 30)
                ForEach(days, id: \.self) { day in row(day, hours) }
            }
            .padding(.bottom, 24).padding(.horizontal, 8)
        }
        .padding(.horizontal, -8)
        .scrollBounceBehavior(.basedOnSize)
    }

    private func row(_ day: Day, _ hours: Hours) -> some View {
        let seconds = model.study.seconds(on: day), isToday = day == model.today
        return HStack(spacing: 0) {
            Button { pick(day) } label: {
                HStack(spacing: 4) {
                    Text(day.start().formatted(.dateTime.weekday(.abbreviated)))
                        .foregroundStyle(isToday || hovered == day ? Theme.ink : Theme.quiet)
                        .frame(width: 32, alignment: .leading)
                    // Today is marked as it is in the calendar.
                    Text("\(day.day)").monospacedDigit()
                        .foregroundStyle(isToday ? Theme.paper : day > model.today && hovered != day ? Theme.quiet : Theme.ink)
                        .frame(width: 24, height: 18)
                        .background { if isToday { Capsule().fill(Theme.ink) } }
                }
                .fontWeight(isToday ? .semibold : .regular)
                .frame(width: labelWidth, height: rowHeight, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            Timeline(study: model.study, today: model.today, now: model.now, day: day, hours: hours, thickness: 24, detail: $detail)
            Text(seconds > 0 ? TimeText.short(seconds) : "").monospacedDigit()
                .fontWeight(isToday ? .semibold : .regular)
                .frame(width: totalWidth, alignment: .trailing)
        }
        .frame(height: rowHeight)
        .background { RoundedRectangle(cornerRadius: 8).fill(Theme.ink.opacity(hovered == day ? 0.03 : 0)).padding(.horizontal, -8) }
        .contentShape(Rectangle())
        .onTapGesture { pick(day) }
        .onHover { inside in if inside { hovered = day } else if hovered == day { hovered = nil } }
        .animation(.easeOut(duration: 0.15), value: hovered)
        .help("Open this day")
    }
}
