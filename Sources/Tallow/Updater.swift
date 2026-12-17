import AppKit
import CryptoKit
import Security
import SwiftUI
import TallowCore

/// Finds a newer Tallow on GitHub and, when asked, swaps this copy for it and reopens.
@MainActor @Observable final class Updater {
    enum State: Equatable {
        case idle, checking, current, updated
        case available(Release), installing(Release)
        case failed(String, Release?)
    }

    private(set) var state = State.idle
    /// The new version there is to install, if any.
    var offer: Release? {
        switch state {
        case .available(let release), .installing(let release), .failed(_, .some(let release)): release
        default: nil
        }
    }
    var checksDaily: Bool { didSet { defaults.set(!checksDaily, forKey: "skipsUpdateChecks") } }
    let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
    static let downloadPage = URL(string: "https://github.com/tomtan2007/tallow/releases/latest")!

    private let defaults: UserDefaults
    private var timer: Timer?
    private var lastCheck = Date.distantPast
    private var feed = URL(string: "https://api.github.com/repos/tomtan2007/tallow/releases/latest")!
    private var isTrusted: (URL) -> Bool = Release.isOnGitHub

    init(defaults: UserDefaults = .standard, state: State = .idle) {
        self.defaults = defaults
        self.state = state
        checksDaily = !defaults.bool(forKey: "skipsUpdateChecks")
        #if DEBUG
        // Lets a test serve its own release.
        if let text = ProcessInfo.processInfo.environment["TALLOW_FEED"], let url = URL(string: text) {
            feed = url
            isTrusted = { $0.host() == "127.0.0.1" }
        }
        #endif
    }

    /// Checks at launch, then once a day.
    func start() {
        if defaults.string(forKey: "updatingTo") == version { state = .updated }
        defaults.removeObject(forKey: "updatingTo")
        let timer = Timer(timeInterval: 3600, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.checkQuietly() }
        }
        timer.tolerance = 600
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        checkQuietly()
        #if DEBUG
        if ProcessInfo.processInfo.environment["TALLOW_FEED_INSTALL"] != nil {
            Task { await check(); if let offer { await install(offer) }; print("update ended: \(state)"); fflush(stdout) }
        }
        #endif
    }

    private func checkQuietly() {
        guard checksDaily, Date().timeIntervalSince(lastCheck) > 86400 else { return }
        Task { await check(quietly: true) }
    }

    /// A quiet check says nothing unless there is an update.
    func check(quietly: Bool = false) async {
        switch state {
        case .checking, .installing: return
        case .available where quietly: return
        default: break
        }
        let before = state
        if !quietly { state = .checking }
        let found: Release?
        do {
            var request = URLRequest(url: feed, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
            request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
            let (data, reply) = try await URLSession.shared.data(for: request)
            found = (reply as? HTTPURLResponse)?.statusCode == 200 ? Release(data, trusting: isTrusted) : nil
        } catch { found = nil }
        // Someone may have pressed a button while a quiet check was out.
        guard state == (quietly ? before : .checking) else { return }
        guard let found else {
            if !quietly { state = .failed("Couldn’t check for updates. Check your connection and try again.", nil) }
            return
        }
        lastCheck = Date()
        if found.isNewer(than: version) { state = .available(found) } else if !quietly { state = .current }
    }

    func install(_ release: Release) async {
        if case .installing = state { return }
        state = .installing(release)
        let app = Bundle.main.bundleURL, id = Bundle.main.bundleIdentifier ?? ""
        do {
            let old = try await Task.detached { try await Installer.replace(app, id: id, with: release) }.value
            defaults.set(release.version, forKey: "updatingTo")
            try Installer.reopen(app, discarding: old)
            // A running timer is saved, and picks up where it should be.
            NSApp.terminate(nil)
        } catch {
            state = .failed((error as? Installer.Problem)?.text ?? "The update couldn’t be installed. Try again.", release)
        }
    }

    func dismiss() { state = .idle }
}

private enum Installer {
    struct Problem: Error { let text: String }

    /// Returns the folder holding the replaced copy. Until the last step nothing has changed, and a failed last step is undone.
    static func replace(_ app: URL, id: String, with release: Release) async throws -> URL {
        let files = FileManager.default
        guard app.pathExtension == "app", !app.path.contains("/AppTranslocation/"),
              files.isWritableFile(atPath: app.deletingLastPathComponent().path) else {
            throw Problem(text: "Tallow can’t update itself here. Move it to Applications, open it there and try again.")
        }

        let zip: URL
        do {
            let (file, reply) = try await URLSession.shared.download(from: release.download)
            guard (reply as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
            zip = file
        } catch { throw Problem(text: "The download didn’t finish. Check your connection and try again.") }
        defer { try? files.removeItem(at: zip) }

        let damaged = Problem(text: "The download is damaged, so nothing was changed. Try again.")
        let sum = SHA256.hash(data: try Data(contentsOf: zip)).map { String(format: "%02x", $0) }.joined()
        guard sum == release.checksum else { throw damaged }

        // On the same disk as the app, so the last step is a quick rename.
        let folder = try files.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: app, create: true)
        var keepsFolder = false
        defer { if !keepsFolder { try? files.removeItem(at: folder) } }
        let new = folder.appending(path: "Tallow.app"), old = folder.appending(path: "Old.app")
        guard try run("/usr/bin/ditto", ["-x", "-k", zip.path, folder.path]) == 0,
              let info = NSDictionary(contentsOf: new.appending(path: "Contents/Info.plist")),
              info["CFBundleIdentifier"] as? String == id,
              info["CFBundleShortVersionString"] as? String == release.version,
              isIntact(new) else { throw damaged }
        if let needed = info["LSMinimumSystemVersion"] as? String {
            let parts = needed.split(separator: ".").map { Int($0) ?? 0 } + [0, 0, 0]
            guard ProcessInfo.processInfo.isOperatingSystemAtLeast(.init(majorVersion: parts[0], minorVersion: parts[1], patchVersion: parts[2])) else {
                throw Problem(text: "Tallow \(release.version) needs macOS \(needed) or later.")
            }
        }

        do { try files.moveItem(at: app, to: old) } catch {
            throw Problem(text: "macOS didn’t let Tallow replace itself. Download the new version instead.")
        }
        do { try files.moveItem(at: new, to: app) } catch {
            // Keep the old copy wherever it is, if it can't go back.
            do { try files.moveItem(at: old, to: app) } catch { keepsFolder = true }
            throw Problem(text: "The update couldn’t be installed. Try again.")
        }
        keepsFolder = true
        return folder
    }

    /// Waits for this copy to quit, then opens the new one.
    static func reopen(_ app: URL, discarding folder: URL) throws {
        let shell = Process()
        shell.executableURL = URL(fileURLWithPath: "/bin/sh")
        shell.arguments = ["-c", #"while kill -0 "$1" 2>/dev/null; do sleep 0.2; done; open "$2"; rm -rf "$3""#,
                           "sh", String(ProcessInfo.processInfo.processIdentifier), app.path, folder.path]
        try shell.run()
    }

    private static func isIntact(_ app: URL) -> Bool {
        var code: SecStaticCode?
        guard SecStaticCodeCreateWithPath(app as CFURL, [], &code) == errSecSuccess, let code else { return false }
        let flags = SecCSFlags(rawValue: kSecCSCheckAllArchitectures | kSecCSStrictValidate | kSecCSCheckNestedCode)
        return SecStaticCodeCheckValidity(code, flags, nil) == errSecSuccess
    }

    private static func run(_ tool: String, _ arguments: [String]) throws -> Int32 {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = arguments
        try process.run()
        process.waitUntilExit()
        return process.terminationStatus
    }
}

/// Says when there is a new version. Takes no room otherwise.
struct UpdateNote: View {
    @Environment(Updater.self) private var updater: Updater?
    @Environment(\.openURL) private var openURL

    var body: some View {
        if let updater {
            Group {
                switch updater.state {
                case .idle: EmptyView()
                case .checking: Text("Checking for updates…").foregroundStyle(Theme.quiet)
                case .current: passing("Tallow \(updater.version) is the latest", updater)
                case .updated: passing("Updated to Tallow \(updater.version)", updater)
                case .available(let release):
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Tallow \(release.version) is here").fontWeight(.semibold)
                        HStack(spacing: 4) {
                            Button("Update") { Task { await updater.install(release) } }.buttonStyle(InkButtonStyle(small: true))
                                .help("Downloads it and reopens Tallow. A running timer keeps going.")
                            Button("What’s New") { openURL(release.page) }.buttonStyle(QuietButtonStyle())
                        }
                    }
                case .installing(let release): Text("Updating to \(release.version)…").foregroundStyle(Theme.quiet)
                case .failed(let problem, let release):
                    VStack(alignment: .leading, spacing: 8) {
                        Text(problem).fixedSize(horizontal: false, vertical: true)
                        HStack(spacing: 4) {
                            Button("Try Again") { Task { if let release { await updater.install(release) } else { await updater.check() } } }
                                .buttonStyle(InkButtonStyle(small: true))
                            if release != nil { Button("Download") { openURL(Updater.downloadPage) }.buttonStyle(QuietButtonStyle()) }
                            Button("Not Now") { updater.dismiss() }.buttonStyle(QuietButtonStyle())
                        }
                    }
                }
            }
            .accessibilityElement(children: .contain)
        }
    }

    private func passing(_ text: String, _ updater: Updater) -> some View {
        Text(text).foregroundStyle(Theme.quiet).task {
            try? await Task.sleep(for: .seconds(6))
            if !Task.isCancelled { updater.dismiss() }
        }
    }
}
