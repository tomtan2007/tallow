import SwiftUI
import TallowCore

struct PanelView: View {
    static let width: CGFloat = 300
    @Bindable var model: AppModel
    let sounds: SoundPlayer
    @State private var showsSettings = false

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
                Spacer()
                Button("Cancel") { model.cancel() }
            } else if model.isPomodoro {
                Button("Skip") { model.skipRound() }
                Spacer()
                Button("Restart rounds") { model.restartRounds() }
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

    private var footer: some View {
        HStack(spacing: 0) {
            Group {
                modeButton(.timer, "Timer")
                modeButton(.pomodoro, "Pomodoro")
            }
            .disabled(model.engine.isActive)
            .help(model.engine.isActive ? "Cancel the timer to switch" : "")
            Spacer()
            Button { model.settings.showsFloating.toggle() } label: {
                Image(systemName: model.settings.showsFloating ? "pip.fill" : "pip")
            }
            .buttonStyle(QuietButtonStyle(on: model.settings.showsFloating))
            .help(model.settings.showsFloating ? "Hide floating display" : "Show floating display")
            .accessibilityLabel("Floating display")
            .accessibilityAddTraits(model.settings.showsFloating ? .isSelected : [])
            Button { showsSettings = true } label: { Image(systemName: "gearshape") }
                .buttonStyle(QuietButtonStyle())
                .help("Settings").accessibilityLabel("Settings")
        }
    }

    private func modeButton(_ mode: Mode, _ name: String) -> some View {
        let on = model.settings.mode == mode
        return Button(name) { model.setMode(mode) }
            .buttonStyle(QuietButtonStyle(on: on))
            .fontWeight(on ? .semibold : .regular)
            .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// The time, and one line that says what it means.
private struct ClockFace: View {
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
            Text(note).foregroundStyle(Theme.quiet).lineLimit(1).minimumScaleFactor(0.85)
        }
    }

    private var note: String {
        if rejected { return "Try 25, 1:30:00 or 1h 20m" }
        let round = model.isPomodoro ? model.sequence.round.title : nil
        if let end = model.endsAt {
            let time = end.formatted(date: .omitted, time: .shortened)
            return round.map { "\($0) until \(time)" } ?? "Until \(time)"
        }
        if model.isPaused { return round.map { "\($0), paused" } ?? "Paused" }
        if let round { return "\(round), round \(model.sequence.number) of \(model.settings.plan.roundsPerSet)" }
        return model.isFinished ? "Time’s up" : " "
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
