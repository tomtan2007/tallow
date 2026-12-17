import CryptoKit
import Foundation
import Observation

/// The Supabase project that holds accounts. Without one, the friends page is hidden.
public struct Server: Sendable {
    public let url: URL
    public let key: String

    /// Refuses a secret key, which would give everyone who has the app full access.
    public init?(url: String?, key: String?) {
        let text = (url ?? "").trimmingCharacters(in: .whitespaces), key = (key ?? "").trimmingCharacters(in: .whitespaces)
        guard !key.isEmpty, !Server.isSecret(key), let url = URL(string: text), let host = url.host() else { return nil }
        guard url.scheme == "https" || (url.scheme == "http" && ["localhost", "127.0.0.1"].contains(host)) else { return nil }
        self.url = url
        self.key = key
    }

    static func isSecret(_ key: String) -> Bool {
        if key.hasPrefix("sb_secret_") { return true }
        let parts = key.split(separator: ".")
        guard parts.count == 3 else { return false }
        var body = parts[1].replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        body += String(repeating: "=", count: (4 - body.count % 4) % 4)
        struct Claims: Decodable { let role: String? }
        return Data(base64Encoded: body).flatMap { try? JSONDecoder().decode(Claims.self, from: $0) }?.role == "service_role"
    }
}

public struct Person: Decodable, Identifiable, Equatable, Sendable {
    public enum Status: String, Decodable, Sendable { case friend, incoming, outgoing }

    public let id: UUID
    public let handle, name: String
    public let status: Status
    /// Whether you let them see your sessions, and whether they let you see theirs.
    public let seesMine, showsMe: Bool
    var studyingUntil: Double?
    var awayUntil: Double?
    let days: [String: Int]
    let details: [String: [SharedSession]]
    public let bio: String
    let photoID: String?

    enum CodingKeys: String, CodingKey {
        case id, handle, name, status, days, details, bio
        case photoID = "photo_id"
        case studyingUntil = "studying_until", awayUntil = "away_until", seesMine = "sees_mine", showsMe = "shows_me"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        handle = try c.decode(String.self, forKey: .handle)
        name = try c.decode(String.self, forKey: .name)
        status = try c.decode(Status.self, forKey: .status)
        days = try c.decode([String: Int].self, forKey: .days)
        studyingUntil = try c.decodeIfPresent(Double.self, forKey: .studyingUntil)
        awayUntil = try c.decodeIfPresent(Double.self, forKey: .awayUntil)
        seesMine = try c.decodeIfPresent(Bool.self, forKey: .seesMine) ?? false
        showsMe = try c.decodeIfPresent(Bool.self, forKey: .showsMe) ?? false
        bio = try c.decodeIfPresent(String.self, forKey: .bio) ?? ""
        photoID = try c.decodeIfPresent(String.self, forKey: .photoID)
        // Written by their app, so one odd entry shouldn't hide everyone.
        details = (try? c.decodeIfPresent([String: [SharedSession]].self, forKey: .details)) ?? [:]
    }

    public func seconds(on day: Day) -> TimeInterval { TimeInterval(days[day.text] ?? 0) }
    public func isStudying(at now: Date) -> Bool { studyingUntil.map { $0 > now.timeIntervalSince1970 } ?? false }
    public func isAway(at now: Date) -> Bool { !isStudying(at: now) && awayUntil.map { $0 > now.timeIntervalSince1970 } ?? false }

    /// What they are studying now, if they show you and it has a name.
    public func topic(at now: Date) -> String? {
        guard isStudying(at: now), let live = details.max(by: { $0.key < $1.key })?.value.first(where: { $0.live }) else { return nil }
        return [live.name, live.subject ?? ""].first { !$0.isEmpty }
    }

    /// Their shared sessions, in the form the dashboard draws.
    @MainActor public func study(calendar: Calendar = .current) -> StudyStore {
        var subjects: [String: Subject] = [:], sessions: [StudySession] = []
        for (key, list) in details.sorted(by: { $0.key < $1.key }) {
            guard let day = Day(text: key) else { continue }
            for s in list {
                if let name = s.subject, subjects[name] == nil { subjects[name] = Subject(id: UUID(), name: name, color: s.color.flatMap(SubjectColor.init) ?? .blue) }
                let spans = s.spans.filter { $0.count == 2 && $0[1] > $0[0] }.map { Span(start: Date(timeIntervalSince1970: $0[0]), end: Date(timeIntervalSince1970: $0[1])) }
                sessions.append(StudySession(id: UUID(), name: s.name, subjectID: s.subject.flatMap { subjects[$0]?.id }, day: day, done: s.done, spans: spans))
            }
        }
        return StudyStore(subjects: subjects.values.sorted { $0.name < $1.name }, sessions: sessions, calendar: calendar)
    }
}

/// One session on one day, as a chosen friend sees it.
struct SharedSession: Codable, Equatable, Sendable {
    let name: String
    let subject, color: String?
    let done, live: Bool
    let spans: [[Double]]
}

public struct Profile: Decodable, Equatable, Sendable {
    public let id: UUID
    public let handle, name: String
    public let bio: String?
    let photoID: String?

    enum CodingKeys: String, CodingKey { case id, handle, name, bio, photoID = "photo_id" }
}

public enum PhotoChange: Equatable, Sendable { case keep, remove, set(Data) }

extension Day {
    /// "2026-03-10", as the server stores it.
    var text: String { String(format: "%04d-%02d-%02d", year, month, day) }

    init?(text: String) {
        let parts = text.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3, (1...12).contains(parts[1]), (1...31).contains(parts[2]) else { return nil }
        (year, month, day) = (parts[0], parts[1], parts[2])
    }
}

/// Where the sign-in is kept between launches.
public struct SessionVault {
    let load: () -> Data?
    let save: (Data?) -> Void

    public init(load: @escaping () -> Data?, save: @escaping (Data?) -> Void) {
        self.load = load
        self.save = save
    }
}

/// Signing in, friends, and sharing daily totals. Session and subject names are sent only while a friend is chosen to see them.
@MainActor @Observable
public final class Account {
    public enum Stage { case signedOut, signingIn, loading, needsProfile, ready }
    public typealias Send = @Sendable (URLRequest) async throws -> (Data, URLResponse)
    public static let callbackScheme = "tallow"

    struct Session: Codable, Equatable {
        var access, refresh: String
        var expires: Date
        let user: UUID
        var name: String
    }

    private struct Problem: Error { let text: String }
    /// The sign-in changed while a request was out, so its answer no longer matters.
    private struct Stale: Error {}

    public private(set) var me: Profile?
    public private(set) var people: [Person] = []
    /// JPEGs of you and your friends, as their apps sent them.
    public private(set) var photos: [UUID: Data] = [:]
    /// What went wrong last, in words to show.
    public private(set) var problem: String?
    public private(set) var isBusy = false
    /// Friends to notify about, kept on this Mac.
    public private(set) var watched: Set<UUID> = []
    private var session: Session?
    private var hasLoaded = false
    private var isSigningIn = false

    /// Called once a new profile exists, when there is first something to share with.
    @ObservationIgnored public var onNewProfile: (() -> Void)?
    @ObservationIgnored private let server: Server
    @ObservationIgnored private let vault: SessionVault
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let send: Send
    @ObservationIgnored private let clock: () -> Date
    @ObservationIgnored private var renewal: Task<Session, Error>?
    /// A watched friend started (true) or stopped (false).
    @ObservationIgnored public var onFriendChange: ((Person, Bool) -> Void)?
    @ObservationIgnored private var photoIDs: [UUID: String] = [:]
    @ObservationIgnored private var isLoadingPhotos = false
    @ObservationIgnored private var sentPresence: Presence?
    @ObservationIgnored private var sentDetails: [String: [SharedSession]] = [:]
    @ObservationIgnored private var awaySince: Date?
    @ObservationIgnored private var seen: [UUID: Bool] = [:]
    @ObservationIgnored private var seenAt = Date.distantPast
    @ObservationIgnored private var isSharing = false
    @ObservationIgnored private var shareAgain = false

    public init(server: Server, vault: SessionVault, defaults: UserDefaults = .standard,
                send: @escaping Send = { try await URLSession.shared.data(for: $0) }, clock: @escaping () -> Date = { Date() }) {
        self.server = server
        self.vault = vault
        self.defaults = defaults
        self.send = send
        self.clock = clock
        session = vault.load().flatMap { try? JSONDecoder().decode(Session.self, from: $0) }
        loadWatched()
    }

    public var stage: Stage {
        if session == nil { return isSigningIn ? .signingIn : .signedOut }
        if me != nil { return .ready }
        return hasLoaded ? .needsProfile : .loading
    }

    public var user: UUID? { session?.user }
    /// The name on the Google account, as a starting point for a profile.
    public var suggestedName: String { session?.name ?? "" }
    public var friends: [Person] { people.filter { $0.status == .friend } }

    // MARK: Signing in

    /// `browser` opens a page and returns the address it was sent back to, or nil if the person closed it.
    public func signIn(browser: (URL) async throws -> URL?) async {
        guard session == nil, !isSigningIn else { return }
        isSigningIn = true
        problem = nil
        defer { isSigningIn = false }
        do {
            let verifier = Account.random()
            guard let back = try await browser(authorizeURL(verifier)) else { return }
            let items = URLComponents(url: back, resolvingAgainstBaseURL: false)?.queryItems ?? []
            guard let code = items.first(where: { $0.name == "code" })?.value else {
                throw Problem(text: "Google didn’t finish signing you in. Try again.")
            }
            keep(try await token("pkce", ["auth_code": code, "code_verifier": verifier]))
            await load()
        } catch let error as Problem {
            problem = error.text
        } catch {
            problem = "Couldn’t reach the sign-in page. Check your connection and try again."
        }
    }

    private func authorizeURL(_ verifier: String) -> URL {
        let challenge = Account.base64URL(Data(SHA256.hash(data: Data(verifier.utf8))))
        return server.url.appending(path: "auth/v1/authorize").appending(queryItems: [
            .init(name: "provider", value: "google"),
            .init(name: "redirect_to", value: "\(Account.callbackScheme)://signed-in"),
            .init(name: "code_challenge", value: challenge),
            .init(name: "code_challenge_method", value: "s256"),
        ])
    }

    private static func random() -> String {
        base64URL(SymmetricKey(size: .bits256).withUnsafeBytes { Data($0) })
    }

    private static func base64URL(_ data: Data) -> String {
        data.base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
    }

    public func signOut() async {
        guard let old = session else { return }
        _ = try? await post("rest/v1/presence", [Presence(user_id: old.user, studying_until: nil, away_until: nil)], prefer: Account.merge)
        _ = try? await request("POST", "auth/v1/logout", query: [.init(name: "scope", value: "local")])
        forget()
    }

    public func deleteAccount() async {
        await act {
            let user = self.session?.user
            try await self.post("rest/v1/rpc/delete_account", [String: String]())
            if let user {
                self.defaults.removeObject(forKey: Account.sentKey(user))
                self.defaults.removeObject(forKey: Account.watchedKey(user))
            }
            self.forget()
        }
    }

    private func keep(_ new: Session) {
        let changed = session?.user != new.user
        session = new
        if changed { loadWatched() }
        vault.save(try? JSONEncoder().encode(new))
    }

    private func forget() {
        session = nil
        vault.save(nil)
        renewal = nil
        me = nil
        people = []
        photos = [:]
        photoIDs = [:]
        hasLoaded = false
        sentPresence = nil
        sentDetails = [:]
        awaySince = nil
        watched = []
        seen = [:]
        seenAt = .distantPast
    }

    // MARK: Profile and friends

    /// Letters, numbers and underscores, as the server requires.
    public static func cleanHandle(_ text: String) -> String {
        String(text.lowercased().filter { ("a"..."z").contains($0) || ("0"..."9").contains($0) || $0 == "_" }.prefix(20))
    }

    public static let bioLimit = 160
    /// Counted as the server counts, where some emoji are several characters.
    public static func length(_ text: String) -> Int { text.unicodeScalars.count }
    /// One paragraph, without space at the ends.
    public static func cleanBio(_ text: String) -> String {
        text.split(whereSeparator: \.isNewline).joined(separator: " ").trimmingCharacters(in: .whitespaces)
    }

    private func checked(_ handle: String, _ name: String) -> (handle: String, name: String)? {
        let handle = Account.cleanHandle(handle), name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard handle.count >= 3 else { problem = "Use at least 3 letters or numbers for your handle."; return nil }
        guard !name.isEmpty, Account.length(name) <= 40 else { problem = "Use a name of 1 to 40 characters."; return nil }
        return (handle, name)
    }

    /// Saves all of it or none of it. True when it was saved.
    public func saveProfile(handle: String, name: String, bio: String, photo: PhotoChange = .keep) async -> Bool {
        guard let (handle, name) = checked(handle, name) else { return false }
        let bio = Account.cleanBio(bio)
        guard Account.length(bio) <= Account.bioLimit else { problem = "Use at most \(Account.bioLimit) characters for your bio."; return false }
        let image: String? = switch photo { case .keep: nil; case .remove: ""; case .set(let data): data.base64EncodedString() }
        return await act {
            // A dictionary of optionals writes the null for a kept photo, which the server needs to find the function.
            try await self.post("rest/v1/rpc/save_profile", ["new_handle": handle, "new_name": name, "new_bio": bio, "new_photo": image])
            try await self.fetch()
        }
    }

    /// Fetches only photos that are new or changed. Without them people still have initials, so a failure waits for the next load.
    private func loadPhotos() async {
        guard !isLoadingPhotos else { return }
        isLoadingPhotos = true
        defer { isLoadingPhotos = false }
        var current: [UUID: String] = [:]
        for p in people { current[p.id] = p.photoID }
        if let me { current[me.id] = me.photoID }
        for id in photoIDs.keys where current[id] == nil { photos[id] = nil; photoIDs[id] = nil }
        let wanted = current.filter { photoIDs[$0.key] != $0.value }.keys.map(\.uuidString).sorted()
        struct Photo: Decodable { let id, photo: String }
        for start in stride(from: 0, to: wanted.count, by: 20) {
            guard let data = try? await post("rest/v1/rpc/friend_photos", ["wanted": Array(wanted[start..<min(start + 20, wanted.count)])]),
                  let found = try? JSONDecoder().decode([String: Photo].self, from: data) else { return }
            for (key, value) in found {
                guard let id = UUID(uuidString: key) else { continue }
                photos[id] = Data(base64Encoded: value.photo)
                photoIDs[id] = value.id
            }
        }
    }

    public func createProfile(handle: String, name: String, photo: Data? = nil) async {
        guard let (handle, name) = checked(handle, name) else { return }
        await act {
            guard let user = self.session?.user else { return }
            try await self.post("rest/v1/profiles", ["id": user.uuidString, "handle": handle, "name": name])
            // The profile matters more; a photo can be added again later.
            if let photo { _ = try? await self.post("rest/v1/rpc/save_profile", ["new_handle": handle, "new_name": name, "new_bio": "", "new_photo": photo.base64EncodedString()]) }
            try await self.fetch()
            self.onNewProfile?()
        }
    }

    /// True when the request went through, so the field can be cleared.
    public func addFriend(_ text: String) async -> Bool {
        let handle = Account.cleanHandle(text)
        guard !handle.isEmpty else { return false }
        return await act {
            try await self.post("rest/v1/rpc/request_friend", ["friend_handle": handle])
            try await self.fetch()
        }
    }

    public func accept(_ person: Person) async {
        await act {
            try await self.post("rest/v1/rpc/accept_friend", ["friend": person.id.uuidString])
            try await self.fetch()
        }
    }

    /// Ends a friendship, declines a request, or takes one back.
    public func remove(_ person: Person) async {
        await act {
            let id = person.id.uuidString
            _ = try await self.request("DELETE", "rest/v1/friendships", query: [.init(name: "or", value: "(requester.eq.\(id),addressee.eq.\(id))")])
            try await self.fetch()
        }
    }

    /// Lets a friend see your sessions, subjects and study times, or stops that.
    public func setFullVisibility(_ on: Bool, for person: Person) async {
        await act {
            guard let user = self.session?.user else { return }
            if on {
                try await self.post("rest/v1/full_access", [["owner": user.uuidString, "friend": person.id.uuidString]], prefer: "resolution=ignore-duplicates,return=minimal")
            } else {
                _ = try await self.request("DELETE", "rest/v1/full_access", query: [.init(name: "friend", value: "eq.\(person.id.uuidString)")])
            }
            try await self.fetch()
        }
    }

    // MARK: Watching

    private static func watchedKey(_ user: UUID) -> String { "watched-\(user.uuidString)" }

    private func loadWatched() {
        watched = Set((session.flatMap { defaults.stringArray(forKey: Account.watchedKey($0.user)) } ?? []).compactMap(UUID.init))
    }

    public func watch(_ person: Person, _ on: Bool) {
        guard let user = session?.user else { return }
        if on { watched.insert(person.id) } else { watched.remove(person.id) }
        defaults.set(watched.map(\.uuidString).sorted(), forKey: Account.watchedKey(user))
    }

    /// A light check on friends, to call about once a minute. Loads everything only when someone's state changed.
    public func checkIn() async {
        guard me != nil, !watched.isEmpty else { return }
        struct State: Decodable { let id: UUID; let studying, away: Bool }
        guard let data = try? await post("rest/v1/rpc/friends_studying", [String: String]()),
              let states = try? JSONDecoder().decode([State].self, from: data) else { return }
        let now = clock(), latest = Dictionary(states.map { ($0.id, $0) }) { $1 }
        let changed = friends.contains { f in
            let state = latest[f.id], studying = state?.studying ?? false
            return f.isStudying(at: now) != studying || f.isAway(at: now) != (!studying && state?.away ?? false) || seen[f.id] != (studying || state?.away ?? false)
        }
        if changed || clock().timeIntervalSince(seenAt) > Account.longGap {
            try? await fetch()
        } else {
            seenAt = clock()
        }
    }

    private static let longGap: TimeInterval = 600

    /// Compares everyone with the last look. A pause or a break is not a stop.
    private func notice() {
        let now = clock(), wasRecent = now.timeIntervalSince(seenAt) <= Account.longGap
        var next: [UUID: Bool] = [:]
        for person in friends {
            let studying = person.isStudying(at: now), active = studying || person.isAway(at: now)
            next[person.id] = active
            guard let before = seen[person.id], before != active, watched.contains(person.id) else { continue }
            if studying { onFriendChange?(person, true) }
            // After the Mac has slept, a stop from hours ago is not news.
            if !active && wasRecent { onFriendChange?(person, false) }
        }
        seen = next
        seenAt = now
    }

    public func load() async {
        guard session != nil else { return }
        do {
            try await fetch()
            problem = nil
        } catch { show(error) }
    }

    private func fetch() async throws {
        struct Feed: Decodable { let me: Profile?; let people: [Person] }
        let calendar = Calendar.current
        // Eight days back covers the current week wherever it starts.
        let since = Day(clock(), calendar: calendar).adding(-8, calendar: calendar)
        let data = try await post("rest/v1/rpc/friends_feed", ["since": since.text])
        guard let feed = try? JSONDecoder().decode(Feed.self, from: data) else { throw Problem(text: Account.trouble) }
        me = feed.me
        people = feed.people
        hasLoaded = true
        let gone = watched.subtracting(friends.map(\.id))
        if !gone.isEmpty, let user = session?.user {
            watched.subtract(gone)
            defaults.set(watched.map(\.uuidString).sorted(), forKey: Account.watchedKey(user))
        }
        notice()
        await loadPhotos()
    }

    @discardableResult
    private func act(_ work: () async throws -> Void) async -> Bool {
        guard !isBusy else { return false }
        isBusy = true
        problem = nil
        defer { isBusy = false }
        do { try await work(); return true } catch { show(error); return false }
    }

    private func show(_ error: Error) {
        if error is Stale || error is CancellationError { return }
        problem = (error as? Problem)?.text ?? Account.offline
    }

    // MARK: Sharing

    private static func sentKey(_ user: UUID) -> String { "shared-\(user.uuidString)" }

    private struct Presence: Encodable, Equatable {
        let user_id: UUID
        let studying_until, away_until: Date?

        enum CodingKeys: CodingKey { case user_id, studying_until, away_until }
        func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encode(user_id, forKey: .user_id)
            // Written even when nil, to clear the old value.
            try c.encode(studying_until?.ISO8601Format(), forKey: .studying_until)
            try c.encode(away_until?.ISO8601Format(), forKey: .away_until)
        }
    }

    /// Sends the daily totals that changed in the last two weeks, and whether a session is being timed.
    public func share(_ model: AppModel) async {
        guard me != nil else { return }
        if isSharing { shareAgain = true; return }
        isSharing = true
        defer { isSharing = false }
        repeat {
            shareAgain = false
            do { try await shareOnce(model) } catch { return } // The next change or check-in tries again.
        } while shareAgain
    }

    private func shareOnce(_ model: AppModel) async throws {
        guard let user = session?.user else { return }
        let key = Account.sentKey(user), calendar = model.study.calendar
        var sent = defaults.dictionary(forKey: key) as? [String: Int] ?? [:]
        let today = Day(clock(), calendar: calendar)
        var changed: [String: Int] = [:]
        for ago in 0..<14 {
            let day = today.adding(-ago, calendar: calendar), seconds = min(90000, Int(model.study.seconds(on: day)))
            if seconds != sent[day.text] ?? 0 { changed[day.text] = seconds }
        }
        if !changed.isEmpty {
            struct Row: Encodable { let user_id: UUID; let day: String; let seconds: Int }
            try await post("rest/v1/study_days", changed.sorted { $0.key < $1.key }.map { Row(user_id: user, day: $0.key, seconds: $0.value) }, prefer: Account.merge)
            let oldest = today.adding(-14, calendar: calendar).text
            sent = sent.merging(changed) { $1 }.filter { $0.key >= oldest }
            defaults.set(sent, forKey: key)
        }
        // It runs out by itself at the timer's end, so a closed Mac never looks busy for long.
        let until = model.isRunning && model.activeSession != nil ? model.endsAt : nil
        awaySince = model.isAway ? awaySince ?? clock() : nil
        // Gone for half an hour counts as stopping.
        let presence = Presence(user_id: user, studying_until: until, away_until: awaySince.map { $0 + 1800 })
        try await shareDetails(model, user, today)
        if sentPresence != presence {
            try await post("rest/v1/presence", [presence], prefer: Account.merge)
            sentPresence = presence
        }
    }

    /// Sends this week's sessions, only while someone is chosen to see them. The server refuses them otherwise.
    private func shareDetails(_ model: AppModel, _ user: UUID, _ today: Day) async throws {
        guard friends.contains(where: \.seesMine) else { sentDetails = [:]; return }
        struct Row: Encodable { let user_id: UUID; let day: String; let sessions: [SharedSession] }
        let study = model.study, live = model.isRunning ? model.activeSession?.id : nil
        var changed: [String: [SharedSession]] = [:]
        for ago in 0..<8 {
            let day = today.adding(-ago, calendar: study.calendar)
            let sessions = study.sessions(on: day).prefix(100).map { s in
                let subject = study.subject(s.subjectID)
                return SharedSession(name: String(s.name.prefix(200)), subject: subject.map { String($0.name.prefix(100)) }, color: subject?.color.rawValue, done: s.done,
                                     live: s.id == live, spans: study.spans(of: s, on: day).suffix(50).map { [$0.start.timeIntervalSince1970.rounded(), $0.end.timeIntervalSince1970.rounded()] })
            }
            if sessions != sentDetails[day.text] { changed[day.text] = sessions }
        }
        guard !changed.isEmpty else { return }
        try await post("rest/v1/study_details", changed.sorted { $0.key < $1.key }.map { Row(user_id: user, day: $0.key, sessions: $0.value) }, prefer: Account.merge)
        sentDetails.merge(changed) { $1 }
    }

    // MARK: Requests

    private static let offline = "Couldn’t reach the server. Check your connection and try again."
    private static let trouble = "Something went wrong on the server. Try again in a moment."

    private static let merge = "resolution=merge-duplicates,return=minimal"

    @discardableResult
    private func post(_ path: String, _ body: some Encodable, prefer: String? = nil) async throws -> Data {
        try await request("POST", path, body: JSONEncoder().encode(body), prefer: prefer)
    }

    private func request(_ method: String, _ path: String, query: [URLQueryItem] = [], body: Data? = nil, prefer: String? = nil) async throws -> Data {
        let current = try await fresh()
        var r = URLRequest(url: query.isEmpty ? server.url.appending(path: path) : server.url.appending(path: path).appending(queryItems: query), timeoutInterval: 20)
        r.httpMethod = method
        r.httpBody = body
        r.setValue(server.key, forHTTPHeaderField: "apikey")
        r.setValue("Bearer \(current.access)", forHTTPHeaderField: "Authorization")
        r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if let prefer { r.setValue(prefer, forHTTPHeaderField: "Prefer") }
        let (data, response) = try await send(r)
        guard session?.user == current.user else { throw Stale() }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else { throw Account.explain(data, status) }
        return data
    }

    private static func explain(_ data: Data, _ status: Int) -> Problem {
        struct Reply: Decodable { let code: String?; let message: String? }
        let reply = try? JSONDecoder().decode(Reply.self, from: data)
        switch (reply?.code, reply?.message) {
        case ("23505", _): return Problem(text: "That handle is taken. Try another.")
        case (_, "not_found"): return Problem(text: "No one has that handle. Check the spelling with your friend.")
        case (_, "own_handle"): return Problem(text: "That’s your own handle. Share it so friends can add you.")
        case (_, "too_many_requests"): return Problem(text: "You have 30 requests waiting. Cancel some before adding more.")
        default: return Problem(text: trouble)
        }
    }

    /// The session, renewed first if it is about to run out. Only one renewal runs at a time, as each token works once.
    private func fresh() async throws -> Session {
        guard let session else { throw Stale() }
        guard session.expires.timeIntervalSince(clock()) < 60 else { return session }
        if let renewal { return try await renewal.value }
        let task = Task { try await token("refresh_token", ["refresh_token": session.refresh]) }
        renewal = task
        defer { renewal = nil }
        do {
            let new = try await task.value
            guard self.session?.user == session.user else { throw Stale() }
            keep(new)
            return new
        } catch let error as Problem {
            if self.session == session { forget() }
            throw error
        }
    }

    /// Throws a `Problem` only when the server refuses; anything else may work later.
    private func token(_ grant: String, _ body: [String: String]) async throws -> Session {
        var r = URLRequest(url: server.url.appending(path: "auth/v1/token").appending(queryItems: [.init(name: "grant_type", value: grant)]), timeoutInterval: 20)
        r.httpMethod = "POST"
        r.httpBody = try JSONEncoder().encode(body)
        r.setValue(server.key, forHTTPHeaderField: "apikey")
        r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let (data, response) = try await send(r)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        if [400, 401, 403].contains(status) { throw Problem(text: "Your sign-in has ended. Sign in again.") }
        guard status == 200 else { throw URLError(.badServerResponse) }
        struct Reply: Decodable {
            struct User: Decodable { let id: UUID; let user_metadata: Metadata? }
            struct Metadata: Decodable { let full_name: String?; let name: String? }
            let access_token, refresh_token: String
            let expires_in: Double
            let user: User
        }
        let reply = try JSONDecoder().decode(Reply.self, from: data)
        return Session(access: reply.access_token, refresh: reply.refresh_token, expires: clock() + reply.expires_in, user: reply.user.id,
                       name: String((reply.user.user_metadata?.full_name ?? reply.user.user_metadata?.name ?? "").prefix(40)))
    }
}
