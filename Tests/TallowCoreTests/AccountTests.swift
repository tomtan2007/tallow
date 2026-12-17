import Foundation
import Testing
@testable import TallowCore

/// Answers requests from a list of canned replies, and keeps what was asked.
private actor Stub {
    var log: [(path: String, body: String)] = []
    var replies: [String: [(Int, String)]]
    init(_ replies: [String: [(Int, String)]]) { self.replies = replies }
    func answer(_ r: URLRequest) throws -> (Data, URLResponse) {
        let path = r.url!.path().replacingOccurrences(of: "/rest/v1/", with: "").replacingOccurrences(of: "/auth/v1/", with: "")
        log.append((path, String(decoding: r.httpBody ?? Data(), as: UTF8.self)))
        guard var queue = replies[path], let next = queue.first else { throw URLError(.notConnectedToInternet) }
        if queue.count > 1 { queue.removeFirst(); replies[path] = queue }
        return (Data(next.1.utf8), HTTPURLResponse(url: r.url!, statusCode: next.0, httpVersion: nil, headerFields: nil)!)
    }
    func bodies(_ path: String) -> [String] { log.filter { $0.path == path }.map(\.body) }
}

private let user = "11111111-1111-1111-1111-111111111111"
private let token = #"{"access_token":"a2","refresh_token":"r2","expires_in":3600,"user":{"id":"\#(user)","user_metadata":{"full_name":"Ana Ruiz"}}}"#
private let feed = #"{"me":{"id":"\#(user)","handle":"ana","name":"Ana"},"people":[]}"#
private let server = Server(url: "https://example.supabase.co", key: "public")!

@MainActor private final class Vault {
    var data: Data?
    init(expiresIn seconds: TimeInterval? = nil, at now: Date = Date()) {
        data = seconds.map { try! JSONEncoder().encode(Account.Session(access: "a1", refresh: "r1", expires: now + $0, user: UUID(uuidString: user)!, name: "Ana")) }
    }
    var vault: SessionVault { SessionVault(load: { MainActor.assumeIsolated { self.data } }, save: { d in MainActor.assumeIsolated { self.data = d } }) }
}

@MainActor private func account(_ stub: Stub, _ vault: Vault, _ rig: StudyRig) -> Account {
    Account(server: server, vault: vault.vault, defaults: rig.defaults, send: { try await stub.answer($0) }, clock: { rig.time })
}

@Test func serverSettingsAreChecked() {
    #expect(Server(url: "", key: "") == nil && Server(url: "https://a.supabase.co", key: " ") == nil)
    #expect(Server(url: "http://a.supabase.co", key: "k") == nil)
    #expect(Server(url: "http://127.0.0.1:54321", key: "k") != nil)
    #expect(Server(url: "https://a.supabase.co", key: "sb_publishable_x") != nil)
    #expect(Server(url: "https://a.supabase.co", key: "sb_secret_x") == nil)
    func jwt(_ role: String) -> String { "h." + Data(#"{"role":"\#(role)"}"#.utf8).base64EncodedString().replacingOccurrences(of: "=", with: "") + ".s" }
    #expect(Server(url: "https://a.supabase.co", key: jwt("anon")) != nil)
    #expect(Server(url: "https://a.supabase.co", key: jwt("service_role")) == nil)
}

@MainActor @Test func closingTheBrowserIsNotAnError() async {
    let r = StudyRig(), a = account(Stub([:]), Vault(), r)
    await a.signIn { _ in nil }
    #expect(a.stage == .signedOut && a.problem == nil)
}

@MainActor @Test func refusedSignInSaysSo() async {
    let r = StudyRig(), a = account(Stub([:]), Vault(), r)
    await a.signIn { _ in URL(string: "tallow://signed-in?error=access_denied")! }
    #expect(a.stage == .signedOut && a.problem != nil)
}

@MainActor @Test func manyRequestsShareOneRenewal() async {
    let r = StudyRig(), v = Vault(expiresIn: 10, at: r.time)
    let stub = Stub(["token": [(200, token)], "rpc/friends_feed": [(200, feed)]])
    let a = account(stub, v, r)
    async let x: Void = a.load()
    async let y: Void = a.load()
    async let z: Void = a.load()
    _ = await (x, y, z)
    #expect(await stub.bodies("token").count == 1)
    #expect(a.stage == .ready)
    #expect(String(decoding: v.data!, as: UTF8.self).contains("r2"))
}

@MainActor @Test func beingOfflineKeepsYouSignedIn() async {
    let r = StudyRig(), v = Vault(expiresIn: -10, at: r.time), a = account(Stub([:]), v, r)
    await a.load()
    #expect(a.stage == .loading && a.problem != nil && v.data != nil)
}

@MainActor @Test func aRefusedRenewalSignsOut() async {
    let r = StudyRig(), v = Vault(expiresIn: -10, at: r.time), a = account(Stub(["token": [(400, "{}")]]), v, r)
    await a.load()
    #expect(a.stage == .signedOut && a.problem != nil && v.data == nil)
}

@MainActor @Test func onlyTotalsAreSharedAndOnlyWhenTheyChange() async {
    let r = StudyRig(), v = Vault(expiresIn: 1e6, at: r.time)
    let stub = Stub(["rpc/friends_feed": [(200, feed)], "study_days": [(201, "")], "presence": [(201, "")]])
    let a = account(stub, v, r)
    let subject = r.study.addSubject("Secret subject")!
    r.model.setFocusName("Secret plan")
    r.model.setFocusSubject(subject.id)
    r.model.start(minutes: 25)
    r.pass(600)
    await a.share(r.model)
    #expect(await stub.log.isEmpty) // Nothing before there is a profile.
    await a.load()
    await a.share(r.model)
    await a.share(r.model)
    #expect(await stub.bodies("study_days").count == 1)
    #expect(await stub.bodies("presence").count == 1)
    #expect(await stub.bodies("study_days")[0].contains(#""seconds":600"#))
    let sent = await stub.log.map(\.body).joined()
    #expect(!sent.contains("Secret"))
    r.model.cancel()
    r.study.deleteSession(r.study.sessions[0].id)
    await a.share(r.model)
    #expect(await stub.bodies("study_days").last!.contains(#""seconds":0"#))
    #expect(await stub.bodies("presence").last!.contains("null"))
}

@MainActor @Test func aNewProfileSharesStraightAway() async {
    let r = StudyRig(), v = Vault(expiresIn: 1e6, at: r.time)
    let a = account(Stub(["rpc/friends_feed": [(200, feed)], "profiles": [(409, #"{"code":"23505"}"#), (201, "")]]), v, r)
    var calls = 0
    a.onNewProfile = { calls += 1 }
    await a.createProfile(handle: "ana", name: "Ana")
    #expect(calls == 0 && a.problem?.contains("taken") == true)
    await a.createProfile(handle: "ana", name: "Ana")
    #expect(calls == 1 && a.stage == .ready)
}

@MainActor @Test func breaksDoNotShowAsStudying() async {
    let r = StudyRig(), v = Vault(expiresIn: 1e6, at: r.time)
    let stub = Stub(["rpc/friends_feed": [(200, feed)], "presence": [(201, "")]])
    let a = account(stub, v, r)
    await a.load()
    r.model.setMode(.pomodoro)
    r.model.skipRound()
    r.model.start()
    await a.share(r.model)
    let sent = await stub.bodies("presence")
    #expect(sent.count == 1 && sent[0].contains(#""studying_until":null"#))
}

/// Friends as the server lists them.
private func people(studying: Double? = nil, away: Double? = nil, seesMine: Bool = false, details: String = "{}") -> String {
    #"{"me":{"id":"\#(user)","handle":"ana","name":"Ana"},"people":[{"id":"22222222-2222-2222-2222-222222222222","handle":"ben","name":"Ben","status":"friend","studying_until":\#(studying.map { "\($0)" } ?? "null"),"away_until":\#(away.map { "\($0)" } ?? "null"),"sees_mine":\#(seesMine),"shows_me":true,"days":{},"details":\#(details)}]}"#
}

@MainActor @Test func startsAndStopsAreNoticedButBreaksAreNot() async {
    let r = StudyRig(), v = Vault(expiresIn: 1e6, at: r.time), t = r.time.timeIntervalSince1970
    let feeds = [people(studying: t + 900), people(), people(studying: t + 9000), people(away: t + 9000), people(studying: t + 9000), people(), people(studying: t + 90000), people()]
    let a = account(Stub(["rpc/friends_feed": feeds.map { (200, $0) }]), v, r)
    var news: [String] = []
    a.onFriendChange = { news.append("\($0.name) \($1 ? "started" : "stopped")") }
    await a.load()
    a.watch(a.friends[0], true)
    #expect(news.isEmpty) // Already studying at the first look is not a start.
    for _ in 0..<5 { r.time += 60; await a.load() }
    #expect(news == ["Ben stopped", "Ben started", "Ben stopped"])
    r.time += 60; await a.load()
    #expect(news.last == "Ben started" && news.count == 4)
    r.time += 7200; await a.load() // The Mac slept; that stop is old.
    #expect(news.count == 4)
}

@MainActor @Test func onlyWatchedFriendsAreNoticed() async {
    let r = StudyRig(), v = Vault(expiresIn: 1e6, at: r.time)
    let a = account(Stub(["rpc/friends_feed": [(200, people()), (200, people(studying: 1e11)), (200, people())]]), v, r)
    var news = 0
    a.onFriendChange = { _, _ in news += 1 }
    await a.load(); await a.load(); await a.load()
    #expect(news == 0)
    a.watch(a.friends[0], true)
    #expect(account(Stub([:]), v, r).watched == a.watched && a.watched.count == 1)
}

@MainActor @Test func checkingInIsLightUntilSomethingChanges() async {
    let r = StudyRig(), v = Vault(expiresIn: 1e6, at: r.time)
    func state(_ on: Bool) -> (Int, String) { (200, #"[{"id":"22222222-2222-2222-2222-222222222222","studying":\#(on),"away":false}]"#) }
    let stub = Stub(["rpc/friends_feed": [(200, people()), (200, people(studying: 1e11))], "rpc/friends_studying": [state(false), state(false), state(true)]])
    let a = account(stub, v, r)
    var news: [Bool] = []
    a.onFriendChange = { news.append($1) }
    await a.load()
    await a.checkIn()
    #expect(await stub.bodies("rpc/friends_studying").isEmpty) // No one is watched.
    a.watch(a.friends[0], true)
    for _ in 0..<3 { r.time += 60; await a.checkIn() }
    #expect(await stub.bodies("rpc/friends_feed").count == 2)
    #expect(news == [true])
}

@MainActor @Test func detailsGoOutOnlyWhileAFriendMaySeeThem() async {
    let r = StudyRig(), v = Vault(expiresIn: 1e6, at: r.time)
    let stub = Stub(["rpc/friends_feed": [(200, people()), (200, people(seesMine: true)), (200, people())], "study_days": [(201, "")], "presence": [(201, "")], "study_details": [(201, "")]])
    let a = account(stub, v, r)
    r.model.setFocusName("Essay"); r.model.start(minutes: 25); r.pass(600)
    await a.load(); await a.share(r.model)
    #expect(await stub.bodies("study_details").isEmpty)
    await a.load(); await a.share(r.model); await a.share(r.model)
    let sent = await stub.bodies("study_details")
    #expect(sent.count == 1 && sent[0].contains("Essay") && sent[0].contains(#""live":true"#))
    await a.load(); r.pass(60); await a.share(r.model)
    #expect(await stub.bodies("study_details").count == 1)
}

@MainActor @Test func pausingIsAwayForHalfAnHourAtMost() async {
    let r = StudyRig(), v = Vault(expiresIn: 1e6, at: r.time)
    let stub = Stub(["rpc/friends_feed": [(200, feed)], "study_days": [(201, "")], "presence": [(201, "")]])
    let a = account(stub, v, r)
    await a.load()
    r.model.start(minutes: 25); r.pass(600); r.model.togglePause()
    let due = (r.time + 1800).ISO8601Format()
    await a.share(r.model)
    r.time += 300; await a.share(r.model)
    let sent = await stub.bodies("presence")
    #expect(sent.count == 1 && sent[0].contains(due) && sent[0].contains(#""studying_until":null"#))
    r.model.cancel(); await a.share(r.model)
    #expect(await stub.bodies("presence").last!.contains(#""away_until":null"#))
}

@MainActor @Test func aFriendsOddDetailsDoNotHideEveryone() async {
    let r = StudyRig(), v = Vault(expiresIn: 1e6, at: r.time)
    let a = account(Stub(["rpc/friends_feed": [(200, people(details: #"{"2026-03-10":[{"name":5}]}"#)), (200, people(details: #"{"2026-03-10":[{"name":"X","done":false,"live":false,"spans":[[5,1],[7]]}],"junk":[]}"#))]]), v, r)
    await a.load()
    #expect(a.friends.count == 1 && a.friends[0].study().sessions.isEmpty)
    await a.load()
    #expect(a.friends[0].study().sessions.map(\.name) == ["X"] && a.friends[0].study().sessions[0].spans.isEmpty)
}

@MainActor @Test func savingAProfileChecksThenSendsItAll() async {
    let r = StudyRig(), v = Vault(expiresIn: 1e6, at: r.time)
    let stub = Stub(["rpc/friends_feed": [(200, feed)], "rpc/save_profile": [(409, #"{"code":"23505"}"#), (204, "")]])
    let a = account(stub, v, r)
    await a.load()
    #expect(await a.saveProfile(handle: "a", name: "Ana", bio: "") == false)
    #expect(await a.saveProfile(handle: "ana", name: "  ", bio: "") == false)
    #expect(await a.saveProfile(handle: "ana", name: "Ana", bio: String(repeating: "x", count: 161)) == false)
    #expect(await stub.bodies("rpc/save_profile").isEmpty)
    #expect(await a.saveProfile(handle: "ben", name: "Ana", bio: "") == false)
    #expect(a.problem?.contains("taken") == true)
    #expect(await a.saveProfile(handle: "Ana_2", name: " Ana ", bio: "One\n\ntwo ", photo: .keep))
    let sent = await stub.bodies("rpc/save_profile").last!
    #expect(sent.contains(#""new_photo":null"#) && sent.contains(#""new_handle":"ana_2""#) && sent.contains(#""new_bio":"One two""#) && sent.contains(#""new_name":"Ana""#))
    _ = await a.saveProfile(handle: "ana", name: "Ana", bio: "", photo: .remove)
    #expect(await stub.bodies("rpc/save_profile").last!.contains(#""new_photo":"""#))
}

@MainActor @Test func photosAreFetchedOnlyWhenTheyChange() async {
    let r = StudyRig(), v = Vault(expiresIn: 1e6, at: r.time)
    func me(_ id: String) -> (Int, String) { (200, #"{"me":{"id":"\#(user)","handle":"ana","name":"Ana","bio":"Hi","photo_id":\#(id)},"people":[]}"#) }
    func photo(_ id: String, _ text: String) -> (Int, String) { (200, #"{"\#(user)":{"id":"\#(id)","photo":"\#(Data(text.utf8).base64EncodedString())"}}"#) }
    let stub = Stub(["rpc/friends_feed": [me(#""p1""#), me(#""p1""#), me(#""p2""#), me("null")], "rpc/friend_photos": [photo("p1", "one"), photo("p2", "two")]])
    let a = account(stub, v, r), id = UUID(uuidString: user)!
    await a.load(); await a.load()
    #expect(a.photos[id] == Data("one".utf8) && a.me?.bio == "Hi")
    #expect(await stub.bodies("rpc/friend_photos").count == 1)
    await a.load()
    #expect(a.photos[id] == Data("two".utf8))
    await a.load()
    #expect(a.photos.isEmpty)
    #expect(await stub.bodies("rpc/friend_photos").count == 2)
}

/// Two people meet through the real database rules. Needs `node Server/local.mjs` running.
@MainActor @Test(.enabled(if: ProcessInfo.processInfo.environment["TALLOW_SERVER"] != nil))
func twoPeopleBecomeFriends() async throws {
    let server = Server(url: ProcessInfo.processInfo.environment["TALLOW_SERVER"], key: "local")!
    final class Stay: NSObject, URLSessionTaskDelegate, Sendable {
        func urlSession(_ s: URLSession, task: URLSessionTask, willPerformHTTPRedirection r: HTTPURLResponse, newRequest: URLRequest) async -> URLRequest? { nil }
    }
    func join(_ handle: String, _ v: Vault, _ r: StudyRig) async -> Account {
        let a = Account(server: server, vault: v.vault, defaults: r.defaults)
        await a.signIn { url in
            let (_, reply) = try await URLSession.shared.data(for: URLRequest(url: url), delegate: Stay())
            return (reply as? HTTPURLResponse)?.value(forHTTPHeaderField: "Location").flatMap(URL.init(string:))
        }
        #expect(a.stage == .needsProfile && !a.suggestedName.isEmpty)
        await a.createProfile(handle: handle, name: a.suggestedName)
        #expect(a.stage == .ready && a.problem == nil)
        return a
    }
    let tag = String(UUID().uuidString.prefix(6)), ra = StudyRig(), rb = StudyRig(), va = Vault(), vb = Vault()
    ra.time = Date(); ra.model.refreshClock()
    let ana = await join("ana_\(tag)", va, ra), ben = await join("ben_\(tag)", vb, rb)

    #expect(await ana.addFriend("nobody_\(tag)") == false && ana.problem?.contains("No one") == true)
    #expect(await ana.addFriend("@Ben_\(tag)"))
    #expect(ana.people.map(\.status) == [.outgoing])
    await ben.load()
    #expect(ben.people.map(\.status) == [.incoming])
    await ben.accept(ben.people[0])
    #expect(ben.friends.count == 1)

    ra.model.setFocusName("Essay"); ra.model.start(minutes: 25)
    ra.time += 600; ra.model.tick()
    await ana.share(ra.model)
    await ben.load()
    let today = Day(ra.time, calendar: ra.calendar)
    #expect((0...1).map { ben.friends[0].seconds(on: today.adding(-$0, calendar: ra.calendar)) }.reduce(0, +) == 600)
    #expect(ben.friends[0].isStudying(at: Date()))
    #expect(ben.friends[0].topic(at: Date()) == nil && !ben.friends[0].showsMe)
    await ana.load()
    await ana.setFullVisibility(true, for: ana.friends[0])
    #expect(ana.friends[0].seesMine && ana.problem == nil)
    await ana.share(ra.model)
    await ben.load()
    #expect(ben.friends[0].topic(at: Date()) == "Essay" && ben.friends[0].showsMe && !ben.friends[0].seesMine)
    #expect(ben.friends[0].study().sessions.reduce(0) { $0 + $1.seconds } >= 599)
    let jpeg = Data([0xFF, 0xD8, 0xFF, 0xE0] + [UInt8](repeating: 7, count: 2000))
    #expect(await ana.saveProfile(handle: ana.me!.handle + "x", name: "Ana R", bio: "Biology", photo: .set(jpeg)))
    await ben.load()
    #expect(ben.friends[0].name == "Ana R" && ben.friends[0].bio == "Biology" && ben.photos[ben.friends[0].id] == jpeg)
    #expect(await ana.saveProfile(handle: ana.me!.handle, name: "Ana", bio: ""))
    #expect(ana.photos[ana.me!.id] == jpeg)
    ra.model.togglePause()
    await ana.share(ra.model)
    await ben.load()
    #expect(!ben.friends[0].isStudying(at: Date()) && ben.friends[0].isAway(at: Date()))
    await ana.setFullVisibility(false, for: ana.friends[0])
    await ben.load()
    #expect(!ben.friends[0].showsMe && ben.friends[0].study().sessions.isEmpty)

    await ana.remove(ana.people[0])
    await ben.load()
    #expect(ben.people.isEmpty)
    await ana.deleteAccount()
    #expect(ana.stage == .signedOut && va.data == nil)
    await ben.signOut()
    #expect(ben.stage == .signedOut && vb.data == nil)
}
