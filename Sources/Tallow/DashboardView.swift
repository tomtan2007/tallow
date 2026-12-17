import SwiftUI
import TallowCore

struct DashboardView: View {
    let model: AppModel
    @State private var day: Day
    @State private var showsWeek: Bool

    init(model: AppModel, showsWeek: Bool = false) {
        self.model = model
        _day = State(initialValue: model.today)
        _showsWeek = State(initialValue: showsWeek)
    }

    private var study: StudyStore { model.study }

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            VStack(alignment: .leading, spacing: 28) {
                MonthView(model: model, selected: day) { day = $0; showsWeek = false }
                SubjectList(study: study, week: study.week(containing: day))
            }
            .frame(width: 252)
            .padding(.leading, 28).padding(.trailing, 36)
            VStack(alignment: .leading, spacing: 0) {
                header
                if study.saveFailed {
                    Text("Your latest study time couldn’t be saved. Check that your disk isn’t full.")
                        .padding(.top, 12)
                }
                if showsWeek {
                    WeekView(model: model, days: study.week(containing: day)) { day = $0; showsWeek = false }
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
            Text(title).font(.system(size: 26, weight: .light)).lineLimit(1).minimumScaleFactor(0.7)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 12)
            if day != model.today { Button("Today") { day = model.today }.buttonStyle(QuietButtonStyle()) }
            Button { move(-1) } label: { Image(systemName: "chevron.left") }
                .buttonStyle(QuietButtonStyle()).keyboardShortcut("[", modifiers: .command)
                .help(showsWeek ? "Previous week" : "Previous day").accessibilityLabel(showsWeek ? "Previous week" : "Previous day")
            Button { move(1) } label: { Image(systemName: "chevron.right") }
                .buttonStyle(QuietButtonStyle()).keyboardShortcut("]", modifiers: .command)
                .help(showsWeek ? "Next week" : "Next day").accessibilityLabel(showsWeek ? "Next week" : "Next day")
            scopeButton("Day", week: false).padding(.leading, 8)
            scopeButton("Week", week: true)
        }
        .padding(.trailing, -7)
    }

    private func scopeButton(_ name: String, week: Bool) -> some View {
        Button(name) { showsWeek = week }
            .buttonStyle(QuietButtonStyle(on: showsWeek == week))
            .fontWeight(showsWeek == week ? .semibold : .regular)
            .accessibilityAddTraits(showsWeek == week ? .isSelected : [])
    }

    private var title: String {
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
                DayPill(study: model.study, day: day, goal: TimeInterval(model.settings.dailyGoal * 60))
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

    var body: some View {
        let totals = study.totals(over: [day]), all = totals.values.reduce(0, +)
        let order = study.subjects.map { Optional($0.id) } + [nil]
        GeometryReader { geo in
            let scale = geo.size.height / max(goal, all)
            ZStack(alignment: .bottom) {
                Theme.track
                VStack(spacing: 0) {
                    if all > 0 && all < goal * 0.92 { Theme.ink.frame(height: 1.5) }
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
    var struck = false
    let save: (String) -> Void
    @State private var text = ""
    @FocusState private var editing: Bool

    var body: some View {
        TextField(prompt, text: $text, prompt: Text(prompt).foregroundStyle(Theme.quiet))
            .textFieldStyle(.plain)
            .strikethrough(struck && !editing, color: Theme.quiet)
            .foregroundStyle(struck && !editing ? Theme.quiet : Theme.ink)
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
    @FocusState private var adding: Bool

    private var study: StudyStore { model.study }

    var body: some View {
        let sessions = study.sessions(on: day)
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(TimeText.short(study.seconds(on: day))).font(.system(size: 44, weight: .light).monospacedDigit())
                Text("of \(TimeText.short(TimeInterval(model.settings.dailyGoal * 60))) goal").foregroundStyle(Theme.quiet)
            }
            .padding(.top, 10)
            Timeline(model: model, day: day, height: 40, showsHours: true).padding(.top, 14)
            HStack(spacing: 8) {
                SubjectMenu(study: study, selected: newSubject) { newSubject = $0 }
                TextField("New session", text: $newName, prompt: Text("Add a session").foregroundStyle(Theme.quiet))
                    .textFieldStyle(.plain).focused($adding).onSubmit(add)
                if !newName.isEmpty { Button("Add", action: add).buttonStyle(QuietButtonStyle(on: true)) }
            }
            .padding(.horizontal, 10).frame(height: 36)
            .background(Theme.track, in: RoundedRectangle(cornerRadius: 10))
            .padding(.top, 26)
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    if sessions.isEmpty {
                        Text(day < model.today ? "Nothing was recorded this day." : "Add what you want to study, then press play to time it.")
                            .foregroundStyle(Theme.quiet).padding(.top, 4)
                    }
                    ForEach(study.subjects.map(Optional.some) + [nil], id: \.?.id) { subject in
                        let group = sessions.filter { study.subject($0.subjectID)?.id == subject?.id }
                        if !group.isEmpty { section(subject, group) }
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

    private func add() {
        guard !newName.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        study.addSession(newName, subjectID: study.subject(newSubject)?.id, on: day)
        newName = ""
        adding = true
    }

    private func section(_ subject: Subject?, _ sessions: [StudySession]) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 8) {
                Swatch.image(subject?.color).accessibilityHidden(true)
                Text(subject.label).font(.body.weight(.semibold))
                Button { newSubject = subject?.id; adding = true } label: { Image(systemName: "plus") }
                    .buttonStyle(QuietButtonStyle())
                    .help("Add to \(subject.label)").accessibilityLabel("Add to \(subject.label)")
            }
            ForEach(sessions) { row($0, subject) }
        }
    }

    private func row(_ session: StudySession, _ subject: Subject?) -> some View {
        let active = model.activeSession?.id == session.id
        let seconds = study.seconds(of: session, on: day)
        return HStack(spacing: 10) {
            Button { study.edit(session.id) { $0.done.toggle() } } label: {
                ZStack {
                    Circle().fill(session.done ? subject.fill : .clear)
                    Circle().strokeBorder(subject.edge, lineWidth: 1.25)
                    if session.done { Image(systemName: "checkmark").font(.system(size: 9, weight: .bold)) }
                }
                .frame(width: 18, height: 18).frame(width: 24, height: 32).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(session.done ? "Mark \(session.title) not done" : "Mark \(session.title) done")
            NameField(name: session.name, prompt: "Untitled", struck: session.done) { name in
                model.edit(session: session.id) { $0.name = name.trimmingCharacters(in: .whitespaces) }
            }
            if active {
                Text("\(TimeText.format(model.remaining)) left").monospacedDigit()
            }
            Text(seconds > 0 ? TimeText.short(seconds) : "").monospacedDigit().foregroundStyle(Theme.quiet)
                .frame(minWidth: 52, alignment: .trailing)
            if active {
                Button { model.cancel() } label: { Image(systemName: "stop.fill") }
                    .buttonStyle(QuietButtonStyle(on: true))
                    .help("Stop and keep the time so far").accessibilityLabel("Stop")
                    .padding(.trailing, -8)
            }
            Button { if active { model.togglePause() } else { model.start(session: session.id) } } label: {
                Image(systemName: active && model.isRunning ? "pause.fill" : "play.fill")
            }
            .buttonStyle(QuietButtonStyle(on: active))
            .disabled(model.engine.isActive && !active)
            .opacity(model.engine.isActive && !active ? 0.3 : 1)
            .help(active ? (model.isRunning ? "Pause" : "Resume") : "Start timing")
            .accessibilityLabel(active ? (model.isRunning ? "Pause" : "Resume") : "Start timing \(session.title)")
        }
        .padding(.horizontal, 8)
        .background(active ? subject.fill.opacity(0.4) : .clear, in: RoundedRectangle(cornerRadius: 8))
        .padding(.horizontal, -8)
        .contextMenu {
            Menu("Subject") {
                ForEach(study.subjects) { s in Button(s.name) { model.edit(session: session.id) { $0.subjectID = s.id } } }
                Button("No Subject") { model.edit(session: session.id) { $0.subjectID = nil } }
            }
            if session.day < model.today && !session.done {
                Button("Move to Today") { study.edit(session.id) { $0.day = model.today } }
            }
            Button("Delete", role: .destructive) {
                if session.seconds > 0 { deleting = session } else { study.deleteSession(session.id) }
            }
        }
    }
}

// MARK: Timeline

/// When you studied, across one day from midnight to midnight.
private struct Timeline: View {
    let model: AppModel
    let day: Day
    let height: CGFloat
    let showsHours: Bool
    @State private var pointer: CGFloat?

    private struct Block: Identifiable {
        let id: Int
        let session: StudySession
        let span: Span
    }

    private var blocks: [Block] {
        let all = model.study.sessions(on: day).flatMap { s in model.study.spans(of: s, on: day).map { (s, $0) } }
        return all.enumerated().map { Block(id: $0.offset, session: $0.element.0, span: $0.element.1) }
    }

    var body: some View {
        let window = day.interval(model.study.calendar), blocks = blocks
        VStack(alignment: .leading, spacing: 5) {
            if showsHours { Text(caption(blocks, window)).foregroundStyle(Theme.quiet).lineLimit(1) }
            GeometryReader { geo in
                let perSecond = geo.size.width / window.duration
                ZStack(alignment: .topLeading) {
                    RoundedRectangle(cornerRadius: 6).fill(Theme.track)
                    ForEach([6, 12, 18], id: \.self) { hour in
                        Theme.paper.frame(width: 1.5).offset(x: geo.size.width * CGFloat(hour) / 24)
                    }
                    ForEach(blocks) { block in
                        let subject = model.study.subject(block.session.subjectID)
                        RoundedRectangle(cornerRadius: 3).fill(subject.fill)
                            .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(subject.edge, lineWidth: hovered(blocks, window, geo.size.width)?.id == block.id ? 2 : 1))
                            .frame(width: max(3, block.span.seconds * perSecond), height: height - 8)
                            .offset(x: block.span.start.timeIntervalSince(window.start) * perSecond, y: 4)
                    }
                    if day == model.today {
                        Theme.ink.frame(width: 2).offset(x: model.now.timeIntervalSince(window.start) * perSecond - 1)
                    }
                }
                .contentShape(Rectangle())
                .onContinuousHover { phase in
                    if case .active(let p) = phase { pointer = p.x / geo.size.width } else { pointer = nil }
                }
            }
            .frame(height: height)
            .help(showsHours ? "" : hoverText(blocks, window) ?? "")
            if showsHours { HourLabels(day: day) }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Study times")
        .accessibilityValue(blocks.isEmpty ? "None" : blocks.map(describe).joined(separator: ". "))
    }

    private func hovered(_ blocks: [Block], _ window: DateInterval, _ width: CGFloat = 600) -> Block? {
        guard let pointer else { return nil }
        let time = window.start + pointer * window.duration, slack = window.duration / width * 6
        let near = blocks.min { distance($0, time) < distance($1, time) }
        return near.flatMap { distance($0, time) <= slack ? $0 : nil }
    }

    private func distance(_ b: Block, _ t: Date) -> TimeInterval {
        max(b.span.start.timeIntervalSince(t), t.timeIntervalSince(b.span.end), 0)
    }

    private func describe(_ b: Block) -> String {
        let time = (b.span.start..<max(b.span.end, b.span.start + 1)).formatted(date: .omitted, time: .shortened)
        return "\(b.session.title), \(time), \(TimeText.short(b.span.seconds))"
    }

    private func hoverText(_ blocks: [Block], _ window: DateInterval) -> String? { hovered(blocks, window).map(describe) }

    private func caption(_ blocks: [Block], _ window: DateInterval) -> String {
        if let text = hoverText(blocks, window) { return text }
        guard let first = blocks.map(\.span.start).min(), let last = blocks.map(\.span.end).max() else { return "No study time yet" }
        if model.isRunning, model.activeSession != nil, day == model.today {
            return "Started at \(first.formatted(date: .omitted, time: .shortened)), studying now"
        }
        return "Started at \(first.formatted(date: .omitted, time: .shortened)), finished at \(last.formatted(date: .omitted, time: .shortened))"
    }
}

private struct HourLabels: View {
    let day: Day
    var body: some View {
        HStack(spacing: 0) {
            ForEach([0, 6, 12, 18], id: \.self) { hour in
                Text(Calendar.current.date(bySettingHour: hour, minute: 0, second: 0, of: day.start())!.formatted(.dateTime.hour()))
                    .font(.system(size: 11)).foregroundStyle(Theme.quiet)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .accessibilityHidden(true)
    }
}

// MARK: Week

private struct WeekView: View {
    let model: AppModel
    let days: [Day]
    let pick: (Day) -> Void

    var body: some View {
        let study = model.study
        let all = days.reduce(0) { $0 + study.seconds(on: $1) }
        let studied = days.count { study.seconds(on: $0) > 0 }
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(TimeText.short(all)).font(.system(size: 44, weight: .light).monospacedDigit())
                    if studied > 0 {
                        Text("over \(studied) \(studied == 1 ? "day" : "days"), \(TimeText.short(all / Double(studied))) a day").foregroundStyle(Theme.quiet)
                    }
                }
                .padding(.top, 10).padding(.bottom, 18)
                VStack(spacing: 8) {
                    ForEach(days, id: \.self) { day in
                        HStack(spacing: 12) {
                            Button { pick(day) } label: {
                                Text(day.start().formatted(.dateTime.weekday(.abbreviated).day()))
                                    .fontWeight(day == model.today ? .semibold : .regular)
                                    .frame(width: 56, alignment: .leading).contentShape(Rectangle())
                            }
                            .buttonStyle(.plain).help("Open this day")
                            Timeline(model: model, day: day, height: 36, showsHours: false)
                            Text(day > model.today ? "" : TimeText.short(study.seconds(on: day))).monospacedDigit().foregroundStyle(Theme.quiet)
                                .frame(width: 58, alignment: .trailing)
                        }
                    }
                    HourLabels(day: days[0]).padding(.leading, 68).padding(.trailing, 70)
                }
            }
            .padding(.bottom, 24)
        }
    }
}
