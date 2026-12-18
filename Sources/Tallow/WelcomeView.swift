import SwiftUI
import TallowCore

/// First launch: try the timer, sign in, set up a profile, and find Tallow in the menu bar.
struct WelcomeView: View {
    static let size = CGSize(width: 900, height: 580)
    let account: Account
    let signIn: () async -> Void
    let finish: () -> Void
    @State private var madeProfile = false
    @State private var draft = ProfileDraft()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// The old step leaves at once, so two never overlap.
    private static let swap = AnyTransition.asymmetric(insertion: .opacity, removal: .identity)
    private enum Step: Int { case hello, profile, ready }
    private var step: Step {
        switch account.stage {
        case .signedOut, .signingIn, .loading: .hello
        case .needsProfile: .profile
        case .ready: .ready
        }
    }

    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                Group {
                    switch step {
                    case .hello: Hello(account: account, signIn: signIn)
                    case .profile: ProfileForm(account: account, draft: $draft) { madeProfile = true }
                    case .ready: Ready(name: account.me?.name ?? "", isNew: madeProfile, finish: finish)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .transition(Self.swap)
                UpdateNote().padding(.bottom, 18)
                progress
            }
            .padding(.leading, 48).padding(.trailing, 40).padding(.top, 64).padding(.bottom, 36)
            .frame(width: 440)
            ZStack {
                tint
                Group {
                    switch step {
                    case .hello: TryIt()
                    case .profile: Preview(id: account.user, draft: draft)
                    case .ready: MenuBar()
                    }
                }
                .transition(Self.swap)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .foregroundStyle(Theme.ink).tint(Theme.ink).background(Theme.paper)
        .ignoresSafeArea()
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.35), value: step)
        .onChange(of: step, initial: true) { if step == .profile, draft.name.isEmpty { draft.name = account.suggestedName } }
    }

    private var tint: Color {
        switch step {
        case .hello: Color(nsColor: NSColor(hex: 0xDFECFB))
        case .profile: Color(nsColor: NSColor(hex: 0xFCF3D6))
        case .ready: Color(nsColor: NSColor(hex: 0xDFF2E7))
        }
    }

    /// Tallow's pill, filling as you go.
    private var progress: some View {
        HStack(spacing: 6) {
            ForEach(0..<3) { i in
                Capsule().fill(i <= step.rawValue ? Theme.ink : Theme.track).frame(width: i == step.rawValue ? 22 : 8, height: 8)
            }
        }
        .accessibilityElement().accessibilityLabel("Step \(step.rawValue + 1) of 3")
    }
}

struct ProfileDraft: Equatable {
    var name = "", handle = ""
    var photo: Data?
}

private struct Title: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(verbatim: text).font(.system(size: 40, weight: .light)).lineSpacing(-2).fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
    }
}

private struct Trouble: View {
    let text: String?
    var body: some View {
        if let text { Text(text).fixedSize(horizontal: false, vertical: true).padding(.top, 14) }
    }
}

// MARK: Step 1

private struct Hello: View {
    let account: Account
    let signIn: () async -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 64, height: 64).padding(.leading, -6).accessibilityHidden(true)
            Title("Welcome to Tallow").padding(.top, 18)
            Text("A quiet study timer for your menu bar.").font(.title3).foregroundStyle(Theme.quiet).padding(.top, 6)
            VStack(alignment: .leading, spacing: 14) {
                point(.blue, "Time what you study", "Name a session and press play.")
                point(.yellow, "See where your week went", "Every session lands on your timeline.")
                point(.green, "Keep friends company", "See who’s studying, and for how long.")
            }
            .padding(.top, 30)
            Spacer(minLength: 16)
            if account.stage == .loading, account.problem != nil {
                HStack(spacing: 8) {
                    Button("Try Again") { Task { await account.load() } }.buttonStyle(InkButtonStyle())
                    Button("Sign Out") { Task { await account.signOut() } }.buttonStyle(QuietButtonStyle())
                }
            } else {
                Button(busy ? "Finish in your browser…" : "Continue with Google") { Task { await signIn() } }
                    .buttonStyle(InkButtonStyle(wide: true)).keyboardShortcut(.defaultAction).disabled(busy)
            }
            Group {
                if let problem = account.problem { Text(problem) } else {
                    Text("Your account holds your profile and friends. Tallow never sees your Google password. [What’s stored](https://github.com/tomtan2007/tallow/blob/main/PRIVACY.md)")
                        .foregroundStyle(Theme.quiet)
                }
            }
            .font(.callout).frame(height: 34, alignment: .top).padding(.top, 14).padding(.bottom, 22)
        }
    }

    private var busy: Bool { account.stage != .signedOut }

    private func point(_ color: SubjectColor, _ title: String, _ note: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Swatch.image(color).padding(.top, 1).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).fontWeight(.semibold)
                Text(note).foregroundStyle(Theme.quiet)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// The real timer, with nothing saved. Starting it puts you among some made-up friends.
private struct TryIt: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var model = Demo.model()
    private let tick = Timer.publish(every: 0.25, on: .main, in: .common).autoconnect()

    var body: some View {
        VStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .top) {
                    ClockFace(model: model)
                    Spacer(minLength: 8)
                    Button { if model.engine.isActive { model.togglePause() } else { model.start() } } label: {
                        Image(systemName: model.isRunning ? "pause.fill" : "play.fill")
                    }
                    .buttonStyle(RoundButtonStyle()).accessibilityLabel(model.isRunning ? "Pause" : "Start").padding(.top, 4)
                }
                TimeBar(seconds: model.shownSeconds, scale: model.engine.isActive ? model.engine.total : model.draftScale,
                        color: Theme.accent(for: model), editable: !model.engine.isActive) { model.setDraft(seconds: $0) }
                    .padding(.top, 10)
            }
            .padding(.horizontal, 22).padding(.vertical, 20)
            .frame(width: 320)
            .card()
            HStack(spacing: 2) {
                Text(model.engine.isActive ? "Now your friends can see you." : "Try it. Drag the bar, then press play.")
                if model.engine.isActive { Button("Reset") { model.cancel() }.buttonStyle(QuietButtonStyle(on: true)) }
            }
            .frame(height: 26)
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text(model.isRunning ? "3 studying now" : "2 studying now").fontWeight(.semibold).contentTransition(.numericText())
                    Spacer()
                    Text("Today").foregroundStyle(Theme.quiet)
                }
                .padding(.bottom, 8)
                if model.isRunning {
                    friend("You", "Studying \(model.activeSession?.title ?? "now")", "Just now", isLive: true) { Scene(.day) }
                        .transition(reduceMotion ? .opacity : .opacity.combined(with: .move(edge: .top)))
                }
                friend("Chloe", "Studying Econ reading", "2h 12m", isLive: true) { Scene(.night) }
                friend("Ben", "Studying now", "1h 30m", isLive: true) { SubjectColor.yellow.fill.overlay { Text("B").fontWeight(.medium) } }
                if !model.isRunning { friend("Dev", "On a break", "45m", isLive: false) { Scene(.dusk) }.transition(.opacity) }
            }
            .padding(.horizontal, 22).padding(.vertical, 18)
            .frame(width: 320)
            .clipped()
            .card()
            .padding(.top, 8)
            .accessibilityElement(children: .ignore).accessibilityLabel("An example of friends studying with you")
            .animation(reduceMotion ? nil : .spring(duration: 0.45), value: model.isRunning)
        }
        .onReceive(tick) { _ in if model.isRunning { model.tick() } }
    }
}

private extension TryIt {
    func friend(_ name: String, _ note: String, _ time: String, isLive: Bool, @ViewBuilder picture: () -> some View) -> some View {
        HStack(spacing: 11) {
            picture().frame(width: 32, height: 32).clipShape(Circle())
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: name)
                HStack(spacing: 5) {
                    if isLive { Circle().fill(Theme.live).frame(width: 6, height: 6) }
                    Text(verbatim: note).font(.callout).lineLimit(1).foregroundStyle(isLive ? Theme.ink : Theme.quiet)
                }
            }
            Spacer(minLength: 8)
            Text(time).monospacedDigit().foregroundStyle(Theme.quiet)
        }
        .frame(height: 48)
    }
}

/// A small drawn landscape, standing in for someone's photo.
private struct Scene: View {
    enum Time { case day, night, dusk }
    let colors: [Color]
    init(_ time: Time) {
        let hex = switch time {
        case .day: [0xFBE7A6, 0xF29E7A, 0x8FC7A6, 0x2F7D5B]
        case .night: [0x2D3A66, 0xFBE7A6, 0x8260CE, 0x1B2340]
        case .dusk: [0xF9CBD3, 0xFFFFFF, 0xD4587A, 0x7A2D48]
        }
        colors = hex.map { Color(nsColor: NSColor(hex: $0)) }
    }
    var body: some View {
        Canvas { context, size in
            let s = size.width
            func oval(_ i: Int, _ x: Double, _ y: Double, _ w: Double, _ h: Double) {
                context.fill(Path(ellipseIn: CGRect(x: x * s, y: y * s, width: w * s, height: h * s)), with: .color(colors[i]))
            }
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(colors[0]))
            oval(1, 0.42, 0.24, 0.27, 0.27); oval(2, 0.15, 0.5, 1.17, 1); oval(3, -0.3, 0.64, 1.3, 1)
        }
    }
}

// MARK: Step 2

private struct ProfileForm: View {
    let account: Account
    @Binding var draft: ProfileDraft
    let done: () -> Void
    @State private var photoProblem: String?
    @FocusState private var focus: Field?
    private enum Field { case name, handle }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Title("Set up your profile")
            Text("This is how friends will know it’s you. You can change it any time.").foregroundStyle(Theme.quiet).padding(.top, 8)
            VStack(spacing: 0) {
                field("Name") { TextField("Name", text: $draft.name, prompt: prompt("Your name")).focused($focus, equals: .name).onSubmit { focus = .handle } }
                field("Handle") {
                    TextField("Handle", text: $draft.handle, prompt: prompt("ana_studies")).focused($focus, equals: .handle).onSubmit(create)
                        .onChange(of: draft.handle) { draft.handle = Account.cleanHandle(draft.handle) }
                }
                field("Photo") {
                    Button(draft.photo == nil ? "Choose Photo…" : "Change…") { Task { await choose() } }.buttonStyle(QuietButtonStyle(on: true)).padding(.leading, -7)
                    if draft.photo != nil { Button("Remove") { draft.photo = nil }.buttonStyle(QuietButtonStyle()) }
                    Spacer()
                    if draft.photo == nil { Text("Optional").foregroundStyle(Theme.quiet) }
                }
            }
            .padding(.top, 28)
            Text("Friends type your handle to find you. Use letters, numbers and underscores.").font(.callout).foregroundStyle(Theme.quiet).padding(.top, 14)
            Trouble(text: photoProblem ?? account.problem)
            Spacer(minLength: 16)
            Button("Create Profile", action: create).buttonStyle(InkButtonStyle(wide: true)).keyboardShortcut(.defaultAction)
                .disabled(account.isBusy || draft.handle.count < 3 || draft.name.trimmingCharacters(in: .whitespaces).isEmpty)
            Button("Use a Different Account") { Task { await account.signOut() } }.buttonStyle(QuietButtonStyle())
                .padding(.leading, -7).padding(.top, 10).padding(.bottom, 18)
        }
        .onAppear { focus = draft.name.isEmpty ? .name : .handle }
    }

    private func prompt(_ text: String) -> Text { Text(text).foregroundStyle(Theme.quiet) }

    private func field(_ label: String, @ViewBuilder _ content: () -> some View) -> some View {
        HStack {
            Text(label).foregroundStyle(Theme.quiet).frame(width: 64, alignment: .leading).accessibilityHidden(true)
            content()
        }
        .textFieldStyle(.plain).frame(height: 46)
        .overlay(alignment: .bottom) { Theme.line.frame(height: 1) }
    }

    private func choose() async {
        guard let url = await Photos.choose() else { return }
        draft.photo = Photos.prepare(url) ?? draft.photo
        photoProblem = Photos.prepare(url) == nil ? "Tallow can’t read that file. Try a JPEG, PNG or HEIC picture." : nil
    }

    private func create() {
        photoProblem = nil
        Task {
            done()
            await account.createProfile(handle: draft.handle, name: draft.name, photo: draft.photo)
        }
    }
}

/// How a friend will see you, as you type.
private struct Preview: View {
    let id: UUID?
    let draft: ProfileDraft
    private let levels = [0.35, 0.7, 0.5, 1, 0.6, 0, 0]

    var body: some View {
        VStack(spacing: 22) {
            VStack(spacing: 0) {
                Avatar(id: id, name: draft.name, photo: draft.photo, size: 96)
                Text(verbatim: draft.name.isEmpty ? "Your name" : draft.name).font(.system(size: 26, weight: .light)).lineLimit(1).minimumScaleFactor(0.6).padding(.top, 14)
                Text(verbatim: "@" + (draft.handle.isEmpty ? "handle" : draft.handle)).foregroundStyle(Theme.quiet).lineLimit(1).padding(.top, 1)
                HStack(spacing: 14) {
                    ForEach(levels.indices, id: \.self) { i in
                        Theme.track.overlay(alignment: .bottom) { Theme.blue.frame(height: 30 * levels[i]) }.clipShape(Capsule()).frame(width: 16, height: 30)
                    }
                }
                .padding(.top, 20)
            }
            .padding(.horizontal, 28).padding(.vertical, 30)
            .frame(width: 300)
            .card()
            Text("What your friends will see")
        }
        .accessibilityHidden(true)
    }
}

// MARK: Step 3

private struct Ready: View {
    let name: String
    let isNew: Bool
    let finish: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Title((isNew ? "You’re all set, " : "Welcome back, ") + (name.split(separator: " ").first.map(String.init) ?? name))
            Text("Tallow lives in your menu bar. Look for the small pill at the top of your screen.").font(.title3).foregroundStyle(Theme.quiet)
                .fixedSize(horizontal: false, vertical: true).padding(.top, 10)
            VStack(alignment: .leading, spacing: 14) {
                line("timer", "Click the pill to start a timer.")
                line("calendar", "Open the dashboard to plan and look back.")
                line("person.2", "Add friends by their handle, on the Friends page.")
            }
            .padding(.top, 30)
            Spacer(minLength: 16)
            Button("Start Studying", action: finish).buttonStyle(InkButtonStyle(wide: true)).keyboardShortcut(.defaultAction).padding(.bottom, 22)
        }
    }

    private func line(_ symbol: String, _ text: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol).frame(width: 20).accessibilityHidden(true)
            Text(text)
        }
    }
}

/// Where to look: a corner of the menu bar, with the timer open under its pill.
private struct MenuBar: View {
    @State private var model = MenuBar.running()

    private static func running() -> AppModel {
        var now = Date()
        let model = Demo.model(clock: { now })
        model.start(minutes: 25)
        now += 290
        model.tick()
        return model
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 16) {
                Spacer()
                HStack(spacing: 4) {
                    Image(nsImage: StatusIcon.image(left: 0.8, lit: true)).renderingMode(.template)
                    Text(TimeText.format(model.remaining)).monospacedDigit()
                }
                .frame(width: 72, height: 24)
                .background(Theme.green, in: RoundedRectangle(cornerRadius: 6))
                Image(systemName: "wifi")
                Image(systemName: "battery.75percent")
                Text(Date(), format: .dateTime.weekday(.abbreviated).hour().minute()).frame(width: 84, alignment: .trailing)
            }
            .padding(.horizontal, 18).frame(height: 38)
            .background(Theme.paper)
            PanelView(model: model, sounds: SoundPlayer())
                .clipShape(RoundedRectangle(cornerRadius: 14))
                .card(radius: 14)
                .overlay(alignment: .top) {
                    Image(systemName: "arrowtriangle.up.fill").font(.system(size: 18)).foregroundStyle(Theme.paper).scaleEffect(x: 1.4).offset(x: -20, y: -15)
                }
                .frame(maxWidth: .infinity, alignment: .trailing).padding(.trailing, 56).padding(.top, 20)
            Text("One click on the pill opens your timer").padding(.top, 26)
            Spacer()
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// A timer that saves nothing.
@MainActor private enum Demo {
    static func model(clock: @escaping () -> Date = { Date() }) -> AppModel {
        let suite = "local.tallow.welcome", defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        let model = AppModel(defaults: defaults, study: StudyStore(url: nil), clock: clock)
        model.setFocusName("Read chapter 4")
        return model
    }
}

private extension View {
    func card(radius: CGFloat = 18) -> some View {
        background {
            RoundedRectangle(cornerRadius: radius).fill(Theme.paper)
                .shadow(color: Color(nsColor: NSColor(hex: 0x1E283C)).opacity(0.13), radius: 24, y: 12)
        }
    }
}
