import SwiftUI
import TallowCore

/// How long friends have studied this week, and who is studying now.
struct FriendsView: View {
    let model: AppModel
    let account: Account
    let signIn: () async -> Void
    let allowNotifications: () async -> Bool
    @State var opened: UUID?

    var body: some View {
        Group {
            switch account.stage {
            case .signedOut, .signingIn: SignedOut(account: account, signIn: signIn)
            case .loading: Loading(account: account)
            case .needsProfile: NewProfile(account: account)
            case .ready:
                if let me = account.me, me.id == opened {
                    EditProfile(account: account, me: me) { opened = nil }
                } else if let friend = account.friends.first(where: { $0.id == opened }) {
                    FriendDetail(model: model, account: account, friend: friend, allowNotifications: allowNotifications) { opened = nil }.id(friend.id)
                } else {
                    FriendsList(model: model, account: account) { opened = $0 }
                }
            }
        }
        .task(id: account.stage == .ready) {
            while !Task.isCancelled {
                await account.load()
                try? await Task.sleep(for: .seconds(60))
            }
        }
    }
}

private struct Problem: View {
    let account: Account
    var body: some View {
        if let text = account.problem { Text(text).fixedSize(horizontal: false, vertical: true) }
    }
}

struct InkButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.fontWeight(.semibold).foregroundStyle(Theme.paper)
            .padding(.horizontal, 18).frame(height: 36)
            .background(Theme.ink.opacity(!isEnabled ? 0.35 : configuration.isPressed ? 0.6 : 1), in: Capsule())
            .contentShape(Capsule())
    }
}

private struct SignedOut: View {
    let account: Account
    let signIn: () async -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Study with friends").font(.system(size: 44, weight: .light))
            Text("Friends see your name, how long you study each day, and when you’re studying. They see your sessions and subjects only if you choose them for full visibility.")
                .foregroundStyle(Theme.quiet).frame(maxWidth: 420, alignment: .leading)
            HStack(spacing: 8) {
                Button("Sign in with Google") { Task { await signIn() } }
                    .buttonStyle(InkButtonStyle()).disabled(account.stage == .signingIn)
                if account.stage == .signingIn { Text("Finish signing in in your browser.").foregroundStyle(Theme.quiet) }
            }
            .padding(.top, 16)
            Problem(account: account)
        }
        .padding(.top, 14)
    }
}

private struct Loading: View {
    let account: Account
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if account.problem == nil { Text("Loading your friends…").foregroundStyle(Theme.quiet) }
            Problem(account: account)
            HStack {
                if account.problem != nil { Button("Try Again") { Task { await account.load() } }.buttonStyle(QuietButtonStyle(on: true)) }
                Button("Sign Out") { Task { await account.signOut() } }.buttonStyle(QuietButtonStyle())
            }
            .padding(.leading, -7)
        }
        .padding(.top, 24)
    }
}

private struct NewProfile: View {
    let account: Account
    @State private var name = ""
    @State private var handle = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Choose a handle").font(.system(size: 44, weight: .light))
            Text("Friends type it to find you. People you connect with also see your name.").foregroundStyle(Theme.quiet)
            VStack(spacing: 0) {
                field("Handle", "ana_studies", $handle).onChange(of: handle) { handle = Account.cleanHandle(handle) }
                field("Name", "Your name", $name)
            }
            .frame(width: 360).padding(.top, 8)
            Problem(account: account)
            HStack(spacing: 8) {
                Button("Create Profile", action: create).buttonStyle(InkButtonStyle()).disabled(account.isBusy || handle.count < 3)
                Button("Sign Out") { Task { await account.signOut() } }.buttonStyle(QuietButtonStyle())
            }
            .padding(.top, 12)
        }
        .padding(.top, 14)
        .onAppear { name = account.suggestedName }
    }

    private func field(_ label: String, _ prompt: String, _ text: Binding<String>) -> some View {
        HStack {
            Text(label).foregroundStyle(Theme.quiet).frame(width: 64, alignment: .leading)
            TextField(label, text: text, prompt: Text(prompt).foregroundStyle(Theme.quiet)).textFieldStyle(.plain).onSubmit(create)
        }
        .frame(height: 40)
        .overlay(alignment: .bottom) { Theme.line.frame(height: 1) }
    }

    private func create() { Task { await account.createProfile(handle: handle, name: name) } }
}

/// A whole row that can be opened.
private struct RowButtonStyle: ButtonStyle {
    @State private var hovering = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(Theme.ink.opacity(configuration.isPressed ? 0.06 : hovering ? 0.03 : 0).padding(.horizontal, -8).clipShape(RoundedRectangle(cornerRadius: 8).inset(by: -8)))
            .onHover { hovering = $0 }
    }
}

// MARK: The list

private struct FriendsList: View {
    let model: AppModel
    let account: Account
    let open: (UUID) -> Void
    @State private var handle = ""
    @State private var removing: Person?
    @State private var isDeleting = false
    @FocusState private var adding: Bool

    private var week: [Day] { model.study.week(containing: model.today) }

    /// The busiest day on show fills a pill, so everyone is drawn to one scale.
    private var scale: TimeInterval {
        let mine = week.map { model.study.seconds(on: $0) }
        return max(3600, (mine + account.friends.flatMap { f in week.map { f.seconds(on: $0) } }).max() ?? 0)
    }

    private var friends: [Person] {
        let now = model.now
        return account.friends.filter { $0.isStudying(at: now) } + account.friends.filter { !$0.isStudying(at: now) }
    }

    var body: some View {
        let studying = account.friends.count { $0.isStudying(at: model.now) }, count = account.friends.count
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(studying) studying").font(.system(size: 44, weight: .light).monospacedDigit())
                    Text(count == 0 ? "Add a friend to see when they study" : "of \(count) \(count == 1 ? "friend" : "friends"), right now").foregroundStyle(Theme.quiet)
                }
                Spacer()
                accountMenu
            }
            .padding(.top, 14)
            HStack(spacing: 8) {
                Image(systemName: "plus").foregroundStyle(Theme.quiet).frame(width: 18)
                TextField("Friend’s handle", text: $handle, prompt: Text("Add a friend by handle").foregroundStyle(Theme.quiet))
                    .textFieldStyle(.plain).focused($adding).onSubmit(add)
                if !handle.isEmpty { Button("Ask", action: add).buttonStyle(QuietButtonStyle(on: true)).disabled(account.isBusy) }
            }
            .frame(height: 40)
            .overlay(alignment: .bottom) { (adding ? Theme.ink : Theme.line).frame(height: 1) }
            .padding(.top, 24)
            Problem(account: account).padding(.top, 10)
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    requests
                    columns
                    if let me = account.me {
                        Button { open(me.id) } label: {
                            row(me.id, me.name, label: "You", handle: me.handle, studying: model.isRunning && model.activeSession != nil) { model.study.seconds(on: $0) }
                        }
                            .buttonStyle(RowButtonStyle())
                            .help("Edit your profile")
                    }
                    ForEach(friends) { f in
                        Button { open(f.id) } label: {
                            row(f.id, f.name, handle: f.handle, studying: f.isStudying(at: model.now), topic: f.topic(at: model.now), isAway: f.isAway(at: model.now),
                                marks: (f.seesMine ? ["eye"] : []) + (account.watched.contains(f.id) ? ["bell"] : [])) { f.seconds(on: $0) }
                        }
                            .buttonStyle(RowButtonStyle())
                            .help("Open \(f.name)")
                            .contextMenu { Button("Remove Friend", role: .destructive) { removing = f } }
                    }
                }
                .padding(.vertical, 20)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .confirmationDialog(Text(verbatim: "Remove \(removing?.name ?? "")?"), isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }), presenting: removing) { f in
            Button("Remove Friend", role: .destructive) { Task { await account.remove(f) } }
        } message: { _ in Text("You’ll stop seeing each other’s study time.") }
        .confirmationDialog("Delete your account?", isPresented: $isDeleting) {
            Button("Delete Account", role: .destructive) { Task { await account.deleteAccount() } }
        } message: { Text("This removes your profile, friends and shared totals from the server for good. Study history on this Mac stays.") }
    }

    private var accountMenu: some View {
        Menu {
            Button("Edit Profile…") { if let me = account.me { open(me.id) } }
            Button("Copy Handle") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(account.me?.handle ?? "", forType: .string)
            }
            Button("Sign Out") { Task { await account.signOut() } }
            Divider()
            Button("Delete Account…", role: .destructive) { isDeleting = true }
        } label: { Text(verbatim: "@\(account.me?.handle ?? "")") }
            .menuStyle(.button).buttonStyle(QuietButtonStyle()).fixedSize()
            .help("Your handle and account").padding(.trailing, -7)
    }

    @ViewBuilder private var requests: some View {
        let waiting = account.people.filter { $0.status == .incoming } + account.people.filter { $0.status == .outgoing }
        ForEach(waiting) { p in
            HStack(spacing: 4) {
                person(p.id, p.name, p.handle, note: p.status == .incoming ? "wants to be friends" : "hasn’t answered yet")
                Spacer()
                if p.status == .incoming {
                    Button("Accept") { Task { await account.accept(p) } }.buttonStyle(QuietButtonStyle(on: true)).fontWeight(.semibold)
                    Button("Decline") { Task { await account.remove(p) } }.buttonStyle(QuietButtonStyle())
                } else {
                    Button("Cancel") { Task { await account.remove(p) } }.buttonStyle(QuietButtonStyle())
                }
            }
            .padding(.trailing, -7).frame(height: 52).disabled(account.isBusy)
        }
        if !waiting.isEmpty { Theme.line.frame(height: 1).padding(.vertical, 12) }
    }

    private let pillColumn: CGFloat = 28, timeColumn: CGFloat = 76

    private var columns: some View {
        HStack(spacing: 0) {
            Spacer()
            ForEach(week, id: \.self) { day in
                Text(day.start().formatted(.dateTime.weekday(.narrow))).frame(width: pillColumn)
                    .fontWeight(day == model.today ? .bold : .regular).foregroundStyle(day == model.today ? Theme.ink : Theme.quiet)
            }
            Text("Today").frame(width: timeColumn, alignment: .trailing)
            Text("Week").frame(width: timeColumn, alignment: .trailing)
        }
        .font(.system(size: 11)).foregroundStyle(Theme.quiet).accessibilityHidden(true)
    }

    private func row(_ id: UUID, _ name: String, label: String? = nil, handle: String, studying: Bool, topic: String? = nil, isAway: Bool = false, marks: [String] = [], seconds: @escaping (Day) -> TimeInterval) -> some View {
        let all = week.reduce(0) { $0 + seconds($1) }, today = seconds(model.today)
        return HStack(spacing: 0) {
            person(id, name, label: label, handle, live: studying ? topic.map { "Studying \($0)" } ?? "Studying now" : nil, isAway: isAway, marks: marks)
            Spacer(minLength: 12)
            ForEach(week, id: \.self) { day in
                Theme.track.opacity(day > model.today ? 0.55 : 1)
                    .overlay(alignment: .bottom) { Theme.blue.frame(height: 24 * min(1, seconds(day) / scale)) }
                    .clipShape(Capsule())
                    .frame(width: 14, height: 24).frame(width: pillColumn)
                    .help(TimeText.short(seconds(day)))
            }
            Text(today > 0 ? TimeText.short(today) : "").frame(width: timeColumn, alignment: .trailing)
            Text(all > 0 ? TimeText.short(all) : "").foregroundStyle(Theme.quiet).frame(width: timeColumn, alignment: .trailing)
        }
        .monospacedDigit()
        .frame(height: 56)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: "\(label ?? name)\(studying ? ", studying \(topic ?? "now")" : isAway ? ", on a break" : ""). \(TimeText.short(today)) today, \(TimeText.short(all)) this week"))
    }

    private func person(_ id: UUID, _ name: String, label: String? = nil, _ handle: String, note: String? = nil, live: String? = nil, isAway: Bool = false, marks: [String] = []) -> some View {
        HStack(spacing: 12) {
            Avatar(id: id, name: name, photo: account.photos[id])
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 5) {
                    Text(verbatim: label ?? name).lineLimit(1)
                    ForEach(marks, id: \.self) { Image(systemName: $0).font(.system(size: 10)).foregroundStyle(Theme.quiet) }
                }
                HStack(spacing: 5) {
                    if live != nil { Circle().fill(Theme.ink).frame(width: 6, height: 6) }
                    Text(verbatim: live ?? (isAway ? "On a break" : nil) ?? note.map { "@\(handle) \($0)" } ?? "@\(handle)").font(.callout).lineLimit(1)
                        .foregroundStyle(live != nil ? Theme.ink : Theme.quiet)
                }
            }
        }
    }

    private func add() {
        Task { if await account.addFriend(handle) { handle = "" } }
    }
}
