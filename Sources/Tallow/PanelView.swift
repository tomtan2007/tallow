import SwiftUI
import TallowCore

struct PanelView: View {
    static let width: CGFloat = 300
    @Bindable var model: AppModel
    let sounds: SoundPlayer
    var openDashboard: () -> Void = {}
    @State private var showsSettings = false
    @Environment(Updater.self) private var updater: Updater?

    var body: some View {
        Group {
            if showsSettings {
                SettingsView(model: model, sounds: sounds) { showsSettings = false }.frame(height: 400)
            } else {
                timer
            }
        }
        .frame(width: Self.width)
        .foregroundStyle(Theme.ink)
        .background(Theme.paper.ignoresSafeArea())
    }

    private var timer: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top) {
                ClockFace(model: model)
                Spacer(minLength: 8)
                Button(action: press) { Image(systemName: model.isRunning ? "pause.fill" : "play.fill") }
                    .buttonStyle(RoundButtonStyle())
                    .help(pressName).accessibilityLabel(pressName)
                    .padding(.top, 4)
                    .background {
                        if model.engine.isActive {
                            // Space pauses, but only while there's no text field to type in.
                            Button("", action: model.togglePause).keyboardShortcut(.space, modifiers: []).opacity(0).accessibilityHidden(true)
                        }
                    }
            }
            TimeBar(seconds: model.isFinished && !model.isPomodoro ? 0 : model.shownSeconds, scale: barScale,
                    color: Theme.accent(for: model), editable: !model.engine.isActive && !model.isPomodoro) { model.setDraft(seconds: $0) }
                .padding(.top, 10)
            actions.padding(.top, 6).padding(.horizontal, -7)
            footer.padding(.top, 14).padding(.horizontal, -7)
        }
        .padding(.horizontal, 20).padding(.top, 18).padding(.bottom, 12)
    }

    /// An hour while setting a time, then the timer's own length.
    private var barScale: TimeInterval {
        if model.engine.isActive { return model.engine.total }
        return model.isPomodoro ? TimeInterval(model.plannedSeconds) : model.draftScale
    }

    private var pressName: String { model.isRunning ? "Pause" : model.isPaused ? "Resume" : "Start" }

    private func press() {
        if model.engine.isActive { return model.togglePause() }
        // Ends text editing first, so a typed time is used.
        NSApp.keyWindow?.makeFirstResponder(nil)
        DispatchQueue.main.async { model.start() }
    }

    private var actions: some View {
        HStack(spacing: 0) {
            if model.engine.isActive {
                Button("Add 5 min") { model.add(minutes: 5) }
                status(runningNote)
                Button("Cancel") { model.cancel() }
            } else if model.isPomodoro {
                Button("Skip") { model.skipRound() }
                status("\(model.sequence.round.title), round \(model.sequence.number) of \(model.settings.plan.roundsPerSet)")
                Button("Restart") { model.restartRounds() }.help("Go back to the first round")
            } else {
                ForEach(model.settings.presets, id: \.self) { minutes in
                    if minutes != model.settings.presets.first { Spacer(minLength: 0) }
                    Button("\(minutes)") { model.start(minutes: minutes) }
                        .help("Start \(minutes) minutes").accessibilityLabel("Start \(minutes) minutes")
                }
            }
        }
        .frame(minHeight: 26)
        .monospacedDigit().lineLimit(1)
        .buttonStyle(QuietButtonStyle())
    }

    private func status(_ text: String) -> some View {
        Text(text).foregroundStyle(Theme.quiet).minimumScaleFactor(0.85).frame(maxWidth: .infinity)
    }

    private var runningNote: String {
        guard let end = model.endsAt else { return "Paused" }
        let time = end.formatted(date: .omitted, time: .shortened)
        return model.isBreak ? "Break until \(time)" : "Until \(time)"
    }

    private var footer: some View {
        HStack(spacing: 0) {
            Group {
                modeButton(.timer, "Timer")
                modeButton(.pomodoro, "Pomodoro")
            }
            .disabled(model.engine.isActive)
            .help(model.engine.isActive ? "Cancel the timer to switch" : "")
            Spacer()
            Button(action: openDashboard) { Image(systemName: "calendar") }
                .buttonStyle(QuietButtonStyle())
                .help("Open dashboard").accessibilityLabel("Dashboard")
            Button { model.settings.showsFloating.toggle() } label: {
                Image(systemName: model.settings.showsFloating ? "pip.fill" : "pip")
            }
            .buttonStyle(QuietButtonStyle(on: model.settings.showsFloating))
            .help(model.settings.showsFloating ? "Hide floating display" : "Show floating display")
            .accessibilityLabel("Floating display")
            .accessibilityAddTraits(model.settings.showsFloating ? .isSelected : [])
            Button { showsSettings = true } label: {
                Image(systemName: "gearshape").overlay(alignment: .topTrailing) {
                    if hasUpdate { Circle().fill(Theme.ink).stroke(Theme.paper, lineWidth: 1.5).frame(width: 6, height: 6).offset(x: 2, y: -1) }
                }
            }
                .buttonStyle(QuietButtonStyle())
                .help(hasUpdate ? "Settings, with an update to install" : "Settings").accessibilityLabel(hasUpdate ? "Settings, update available" : "Settings")
        }
    }

    private var hasUpdate: Bool { updater?.offer != nil }

    private func modeButton(_ mode: Mode, _ name: String) -> some View {
        let on = model.settings.mode == mode
        return Button(name) { model.setMode(mode) }
            .buttonStyle(QuietButtonStyle(on: on))
            .fontWeight(on ? .semibold : .regular)
            .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// The time, and one line that says what it means.
struct ClockFace: View {
    let model: AppModel
    @State private var text = ""
    @State private var rejected = false
    @FocusState private var editing: Bool

    private var editable: Bool { !model.engine.isActive && !model.isPomodoro }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Group {
                if editable {
                    TextField("Minutes", text: $text)
                        .textFieldStyle(.plain)
                        .focused($editing)
                        .onSubmit { if commit() { model.start() } }
                        .onChange(of: model.draft, initial: true) { show() }
                        .onChange(of: editing) { _, now in if !now { _ = commit() } }
                        .onChange(of: text) { rejected = false }
                        .tint(Theme.accent(for: model))
                        .help("Type a time, such as 25 or 1h 20m")
                        .accessibilityLabel("Timer length in minutes")
                } else {
                    Text(TimeText.format(model.shownSeconds))
                        .lineLimit(1).minimumScaleFactor(0.6)
                        .opacity(model.isPaused ? 0.5 : 1)
                        .accessibilityLabel("Time left, \(TimeText.format(model.shownSeconds))")
                }
            }
            .font(.system(size: 44, weight: .light).monospacedDigit())
            .frame(height: 50)
            Group {
                if let note { Text(note).foregroundStyle(Theme.quiet).lineLimit(1).minimumScaleFactor(0.85) } else { FocusRow(model: model) }
            }
            .frame(height: 24)
        }
    }

    private var note: String? {
        if rejected { return "Try 25, 1:30:00 or 1h 20m" }
        return model.isFinished && !model.isPomodoro ? "Time’s up" : nil
    }

    private func show() {
        text = TimeText.format(TimeInterval(model.draft))
        rejected = false
    }

    private func commit() -> Bool {
        guard text != TimeText.format(TimeInterval(model.draft)) else { return true }
        guard let seconds = TimeText.parse(text) else {
            rejected = true
            return false
        }
        model.setDraft(seconds: seconds)
        show()
        return true
    }
}

/// What you are studying: a subject and a name, fixed once the timer starts.
private struct FocusRow: View {
    let model: AppModel

    var body: some View {
        let planned = model.study.sessions(on: model.today).filter { !$0.done && !$0.name.isEmpty }
        HStack(spacing: 4) {
            if model.engine.isActive {
                Swatch.image(model.study.subject(model.focus.subjectID)?.color).frame(width: 18)
                Text(model.activeSession?.title ?? (model.focus.name.isEmpty ? "Untitled" : model.focus.name))
                    .foregroundStyle(Theme.quiet).lineLimit(1).help("Rename it in the dashboard")
            } else {
                SubjectMenu(study: model.study, selected: model.focus.subjectID, choose: { model.setFocusSubject($0) }) {
                    if !planned.isEmpty {
                        Section("Today") { ForEach(planned) { s in Button(s.title) { model.choose(s.id) } } }
                    }
                }
                TextField("Session name", text: Binding(get: { model.focus.name }, set: { model.setFocusName($0) }),
                          prompt: Text("Name this session").foregroundStyle(Theme.quiet))
                    .textFieldStyle(.plain)
                    .onSubmit { model.start() }
            }
        }
        .padding(.leading, -3)
    }
}
