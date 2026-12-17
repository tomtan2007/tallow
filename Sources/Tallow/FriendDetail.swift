import SwiftUI
import TallowCore

/// One friend: what you share with them, and their week.
struct FriendDetail: View {
    let model: AppModel
    let account: Account
    let friend: Person
    let allowNotifications: () async -> Bool
    let back: () -> Void
    @State private var day: Day
    @State private var detail: String?
    @State private var notificationsOff = false

    init(model: AppModel, account: Account, friend: Person, allowNotifications: @escaping () async -> Bool, back: @escaping () -> Void) {
        self.model = model
        self.account = account
        self.friend = friend
        self.allowNotifications = allowNotifications
        self.back = back
        _day = State(initialValue: model.today)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Button(action: back) { Label("All friends", systemImage: "chevron.left").labelStyle(.titleAndIcon) }
                    .buttonStyle(QuietButtonStyle()).keyboardShortcut(.cancelAction).padding(.leading, -7).padding(.top, 8)
                HStack(spacing: 18) {
                    Avatar(id: friend.id, name: friend.name, photo: account.photos[friend.id], size: 64)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(verbatim: friend.name).font(.system(size: 44, weight: .light)).lineLimit(1).minimumScaleFactor(0.6)
                        Text(verbatim: status).foregroundStyle(Theme.quiet).lineLimit(1)
                    }
                }
                .padding(.top, 2)
                if !friend.bio.isEmpty {
                    Text(verbatim: friend.bio).textSelection(.enabled).fixedSize(horizontal: false, vertical: true).frame(maxWidth: 520, alignment: .leading).padding(.top, 14)
                }
                VStack(spacing: 0) {
                    option("Full visibility", "Lets them see your session names, subjects and study times, starting with the past week.",
                           isOn: friend.seesMine) { on in Task { await account.setFullVisibility(on, for: friend); await account.share(model) } }
                        .disabled(account.isBusy)
                    option("Notifications", notificationsOff ? "Turn on notifications for Tallow in System Settings first." : "Tells you when they start or stop studying.",
                           isOn: account.watched.contains(friend.id)) { on in Task { await watch(on) } }
                }
                .padding(.top, 20)
                if let problem = account.problem { Text(problem).padding(.top, 12) }
                week.padding(.top, 28)
                if friend.showsMe { sessions } else {
                    Text("You see daily totals. They can turn on full visibility for you from their own friends page.")
                        .foregroundStyle(Theme.quiet).padding(.top, 24)
                }
            }
            .padding(.bottom, 24)
        }
        .scrollBounceBehavior(.basedOnSize)
    }

    private var status: String {
        if friend.isStudying(at: model.now) { return friend.topic(at: model.now).map { "@\(friend.handle), studying \($0)" } ?? "@\(friend.handle), studying now" }
        return friend.isAway(at: model.now) ? "@\(friend.handle), on a break" : "@\(friend.handle)"
    }

    private func option(_ title: String, _ note: String, isOn: Bool, set: @escaping (Bool) -> Void) -> some View {
        Toggle(isOn: Binding(get: { isOn }, set: { set($0) })) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                Text(note).font(.callout).foregroundStyle(Theme.quiet)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .toggleStyle(.switch).controlSize(.small)
        .frame(height: 56)
        .overlay(alignment: .bottom) { Theme.line.frame(height: 1) }
    }

    private func watch(_ on: Bool) async {
        notificationsOff = false
        if on, !(await allowNotifications()) { notificationsOff = true; return }
        account.watch(friend, on)
    }

    private var week: some View {
        let days = model.study.week(containing: model.today), scale = max(3600, days.map { friend.seconds(on: $0) }.max() ?? 0)
        return HStack(spacing: 0) {
            ForEach(days, id: \.self) { d in
                let seconds = friend.seconds(on: d)
                Button { day = d; detail = nil } label: {
                    VStack(spacing: 4) {
                        Text(d.start().formatted(.dateTime.weekday(.narrow))).font(.system(size: 11)).foregroundStyle(d == day ? Theme.paper : Theme.quiet)
                            .frame(width: 20, height: 16).background(d == day ? Theme.ink : .clear, in: Capsule())
                        Theme.track.opacity(d > model.today ? 0.55 : 1)
                            .overlay(alignment: .bottom) { Theme.blue.frame(height: 32 * min(1, seconds / scale)) }
                            .clipShape(Capsule()).frame(width: 18, height: 32)
                        Text(seconds > 0 ? TimeText.short(seconds) : " ").font(.system(size: 11).monospacedDigit()).fixedSize()
                    }
                    .frame(maxWidth: .infinity).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(d.start().formatted(.dateTime.weekday(.wide))), \(TimeText.short(seconds))")
                .accessibilityAddTraits(d == day ? .isSelected : [])
            }
        }
    }

    @ViewBuilder private var sessions: some View {
        let study = friend.study(calendar: model.study.calendar), list = study.sessions(on: day), hours = Hours([day], study: study)
        Text(verbatim: detail ?? day.start().formatted(.dateTime.weekday(.wide).month(.wide).day())).foregroundStyle(detail == nil ? Theme.ink : Theme.quiet)
            .fontWeight(detail == nil ? .semibold : .regular).lineLimit(1).padding(.top, 28)
        ZStack(alignment: .top) {
            HourGrid(hours: hours, day: day, calendar: study.calendar)
            Timeline(study: study, today: model.today, now: model.now, day: day, hours: hours, thickness: 24, detail: $detail).padding(.top, HourGrid.labelHeight)
        }
        .frame(height: HourGrid.labelHeight + 48).padding(.top, 14)
        VStack(alignment: .leading, spacing: 0) {
            if list.isEmpty { Text("Nothing on this day.").foregroundStyle(Theme.quiet) }
            ForEach(Array(list.enumerated()), id: \.offset) { _, s in
                let subject = study.subject(s.subjectID), seconds = study.seconds(of: s, on: day)
                HStack(spacing: 10) {
                    Swatch.image(subject?.color).accessibilityHidden(true)
                    Text(verbatim: s.title).lineLimit(1).strikethrough(s.done, color: Theme.quiet).foregroundStyle(s.done ? Theme.quiet : Theme.ink)
                    if let subject { Text(verbatim: subject.name).foregroundStyle(Theme.quiet).lineLimit(1) }
                    Spacer()
                    Text(seconds > 0 ? TimeText.short(seconds) : "").monospacedDigit().foregroundStyle(Theme.quiet)
                }
                .frame(height: 32)
                .accessibilityElement(children: .combine)
            }
        }
        .padding(.top, 16)
    }
}
