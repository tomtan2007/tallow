import SwiftUI
import TallowCore

/// Your photo, name, handle and bio.
struct EditProfile: View {
    let account: Account
    let me: Profile
    let back: () -> Void
    @State private var name: String
    @State private var handle: String
    @State private var bio: String
    @State private var photo = PhotoChange.keep
    @State private var photoProblem: String?
    @State private var isTargeted = false

    init(account: Account, me: Profile, back: @escaping () -> Void) {
        self.account = account
        self.me = me
        self.back = back
        _name = State(initialValue: me.name)
        _handle = State(initialValue: me.handle)
        _bio = State(initialValue: me.bio ?? "")
    }

    private var shown: Data? {
        switch photo { case .keep: account.photos[me.id]; case .remove: nil; case .set(let data): data }
    }
    private var length: Int { Account.length(Account.cleanBio(bio)) }
    private var hasChanges: Bool {
        photo != .keep || name.trimmingCharacters(in: .whitespacesAndNewlines) != me.name || handle != me.handle || Account.cleanBio(bio) != (me.bio ?? "")
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Button(action: back) { Label("All friends", systemImage: "chevron.left").labelStyle(.titleAndIcon) }
                    .buttonStyle(QuietButtonStyle()).keyboardShortcut(.cancelAction).padding(.leading, -7).padding(.top, 8)
                Text("Your profile").font(.system(size: 44, weight: .light)).padding(.top, 2)
                HStack(spacing: 20) {
                    Button { Task { await choose() } } label: {
                        Avatar(id: me.id, name: name, photo: shown, size: 96)
                            .overlay { Circle().strokeBorder(Theme.ink, lineWidth: isTargeted ? 2 : 0) }
                    }
                    .buttonStyle(.plain).accessibilityLabel("Choose a photo")
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 0) {
                            Button("Choose Photo…") { Task { await choose() } }.buttonStyle(QuietButtonStyle(on: true))
                            if shown != nil {
                                Button("Remove") { photo = account.photos[me.id] == nil ? .keep : .remove }.buttonStyle(QuietButtonStyle())
                            }
                        }
                        .padding(.leading, -7)
                        Text(photoProblem ?? "Or drop a picture on the circle.").font(.callout).foregroundStyle(photoProblem == nil ? Theme.quiet : Theme.ink)
                    }
                }
                .padding(.top, 20)
                .dropDestination(for: URL.self) { urls, _ in
                    guard let url = urls.first(where: \.isFileURL) else { return false }
                    use(url)
                    return true
                } isTargeted: { isTargeted = $0 }
                VStack(spacing: 0) {
                    field("Name") { TextField("Name", text: $name, prompt: prompt("Your name")).onSubmit(save) }
                    field("Handle") {
                        TextField("Handle", text: $handle, prompt: prompt("ana_studies")).onSubmit(save)
                            .onChange(of: handle) { handle = Account.cleanHandle(handle) }
                    }
                    field("Bio") {
                        TextField("Bio", text: $bio, prompt: prompt("What are you studying?"), axis: .vertical).lineLimit(1...4).onSubmit(save)
                        Text("\(Account.bioLimit - length)").font(.callout.monospacedDigit()).fontWeight(length > Account.bioLimit ? .bold : .regular)
                            .foregroundStyle(length > Account.bioLimit ? Theme.ink : Theme.quiet)
                            .accessibilityLabel("\(Account.bioLimit - length) characters left")
                    }
                }
                .padding(.top, 24)
                Text("Only friends see your photo and bio. Anyone you ask, or who asks you, sees your name and handle. Changing your handle doesn’t lose you any friends.")
                    .font(.callout).foregroundStyle(Theme.quiet).frame(maxWidth: 460, alignment: .leading).padding(.top, 14)
                if let problem = account.problem { Text(problem).padding(.top, 14) }
                Button("Save Changes", action: save).buttonStyle(InkButtonStyle())
                    .disabled(!hasChanges || account.isBusy || length > Account.bioLimit).padding(.top, 24)
            }
            .padding(.bottom, 24)
        }
        .scrollBounceBehavior(.basedOnSize)
    }

    private func prompt(_ text: String) -> Text { Text(text).foregroundStyle(Theme.quiet) }

    private func field(_ label: String, @ViewBuilder _ content: () -> some View) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(label).foregroundStyle(Theme.quiet).frame(width: 64, alignment: .leading).accessibilityHidden(true)
            content()
        }
        .textFieldStyle(.plain)
        .padding(.vertical, 12)
        .overlay(alignment: .bottom) { Theme.line.frame(height: 1) }
    }

    private func choose() async {
        if let url = await Photos.choose() { use(url) }
    }

    private func use(_ url: URL) {
        guard let data = Photos.prepare(url) else { photoProblem = "Tallow can’t read that file. Try a JPEG, PNG or HEIC picture."; return }
        photoProblem = nil
        photo = .set(data)
    }

    private func save() {
        guard hasChanges else { return }
        Task { if await account.saveProfile(handle: handle, name: name, bio: bio, photo: photo) { back() } }
    }
}
