import ServiceManagement
import SwiftUI
import TallowCore

struct SettingsView: View {
    @Bindable var model: AppModel
    let sounds: SoundPlayer
    let onDone: () -> Void
    @Environment(Updater.self) private var updater: Updater?
    @State private var presets = ""
    @FocusState private var editingPresets: Bool
    @State private var opensAtLogin = SMAppService.mainApp.status == .enabled
    @State private var loginError: String?

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Settings").font(.title3.weight(.semibold))
                Spacer()
                Button("Done") { savePresets(); onDone() }
                    .buttonStyle(QuietButtonStyle(on: true))
                    .keyboardShortcut(.cancelAction)
            }
            .padding([.horizontal, .top], 16)
            Form {
                if updater?.offer != nil { Section { UpdateNote() } }
                Section {
                    TextField("Presets", text: $presets, prompt: Text("5, 10, 25"))
                        .onSubmit(savePresets)
                        .focused($editingPresets)
                        .onChange(of: editingPresets) { _, now in if !now { savePresets() } }
                } footer: {
                    Text("Up to \(Settings.mostPresets), in minutes, with commas between.").foregroundStyle(Theme.quiet)
                }
                Section("Pomodoro") {
                    Stepper("Focus: \(model.settings.plan.focus) min", value: $model.settings.plan.focus, in: 5...120, step: 5)
                    Stepper("Short break: \(model.settings.plan.shortBreak) min", value: $model.settings.plan.shortBreak, in: 1...30)
                    Stepper("Long break: \(model.settings.plan.longBreak) min", value: $model.settings.plan.longBreak, in: 5...60, step: 5)
                    Stepper("Long break after \(model.settings.plan.roundsPerSet) rounds", value: $model.settings.plan.roundsPerSet, in: 2...8)
                    Toggle("Start the next round automatically", isOn: $model.settings.startsNextRound)
                }
                Section("Dashboard") {
                    Stepper("Daily goal: \(TimeText.short(TimeInterval(model.settings.dailyGoal * 60)))", value: $model.settings.dailyGoal, in: 30...960, step: 30)
                }
                Section("Sound") {
                    Picker("When time’s up", selection: $model.settings.sound) {
                        ForEach(AlarmSound.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                    .onChange(of: model.settings.sound) { play() }
                    Slider(value: $model.settings.volume, in: 0.1...1) { Text("Volume") } onEditingChanged: { if !$0 { play() } }
                        .disabled(model.settings.sound == .none)
                }
                Section("General") {
                    Toggle("Show time left in the menu bar", isOn: $model.settings.showsTimeInMenuBar)
                    Toggle("Open at login", isOn: Binding(get: { opensAtLogin }, set: { setOpensAtLogin($0) }))
                    if let loginError { Text(loginError).font(.callout).foregroundStyle(Theme.quiet) }
                    if let updater {
                        @Bindable var updater = updater
                        Toggle("Check for updates daily", isOn: $updater.checksDaily)
                        LabeledContent("Version \(updater.version)") {
                            if let offer = updater.offer { Text("\(offer.version) is available") }
                            else if updater.state == .idle { Button("Check Now") { Task { await updater.check() } } }
                        }
                        if updater.offer == nil && updater.state != .idle { UpdateNote() }
                    }
                    Button("Quit Tallow") { NSApp.terminate(nil) }
                }
            }
            .formStyle(.grouped)
            .scrollContentBackground(.hidden)
        }
        .tint(Theme.ink)
        .onAppear(perform: showPresets)
    }

    private func savePresets() {
        model.settings.setPresets(from: presets)
        showPresets()
    }

    private func showPresets() { presets = model.settings.presets.map(String.init).joined(separator: ", ") }

    private func play() { sounds.play(model.settings.sound, volume: model.settings.volume) }

    private func setOpensAtLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            loginError = nil
        } catch {
            loginError = "Couldn’t change this. Move Tallow to Applications and try again."
        }
        opensAtLogin = SMAppService.mainApp.status == .enabled
    }
}
