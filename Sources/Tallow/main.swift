import AppKit

MainActor.assumeIsolated {
    let app = NSApplication.shared
    #if DEBUG
    if let flag = CommandLine.arguments.firstIndex(of: "--snapshots"), CommandLine.arguments.count > flag + 1 {
        Snapshots.write(to: URL(fileURLWithPath: CommandLine.arguments[flag + 1]))
        exit(0)
    }
    let checks = CommandLine.arguments.firstIndex(of: "--self-check").map { CommandLine.arguments[$0 + 1] }
    let delegate = checks == nil ? AppDelegate() : AppDelegate(defaults: SelfCheck.defaults(), studyFile: SelfCheck.studyFile)
    if let checks { SelfCheck.run(delegate, saving: URL(fileURLWithPath: checks)) }
    #else
    let delegate = AppDelegate()
    #endif
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    withExtendedLifetime(delegate) { app.run() }
}
