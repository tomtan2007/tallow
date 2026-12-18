import AppKit
import SwiftUI
import TallowCore

/// Black on white in both system appearances. A pastel only says what is running.
enum Theme {
    static let ink = Color.black
    static let paper = Color.white
    static let quiet = Color(nsColor: NSColor(hex: 0x6B6B6B))
    /// For outlines and resting symbols, not for text.
    static let faint = Color(nsColor: NSColor(hex: 0x8C8C8C))
    static let track = Color(nsColor: NSColor(hex: 0xF1F1F1))
    static let line = Color(nsColor: NSColor(hex: 0xECECEC))
    static let blue = Color(nsColor: NSColor(hex: 0xBFD9F7))
    static let pink = Color(nsColor: NSColor(hex: 0xF9CBD3))
    static let green = Color(nsColor: NSColor(hex: 0xBFE6CF))
    /// The dot beside someone studying right now. Stronger than the pastels so a small dot reads.
    static let live = Color(nsColor: NSColor(hex: 0x34C759))

    @MainActor static func accent(for model: AppModel) -> Color {
        if model.isBreak { return green }
        if let subject = model.study.subject(model.focus.subjectID) { return subject.color.fill }
        return model.isPomodoro ? pink : blue
    }
}

extension NSColor {
    convenience init(hex: Int) {
        self.init(srgbRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255,
                  blue: CGFloat(hex & 255) / 255, alpha: 1)
    }
}

/// The one filled button on a screen.
struct RoundButtonStyle: ButtonStyle {
    @State private var hovering = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 17, weight: .semibold))
            .foregroundStyle(Theme.paper)
            .frame(width: 44, height: 44)
            .background(Theme.ink.opacity(configuration.isPressed ? 0.6 : hovering ? 0.8 : 1), in: Circle())
            .contentShape(Circle())
            .onHover { hovering = $0 }
    }
}

/// Text or a symbol that gains a soft background under the pointer.
struct QuietButtonStyle: ButtonStyle {
    var on = false
    var rest = Theme.quiet
    @State private var hovering = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(on || hovering ? Theme.ink : rest)
            .padding(.horizontal, 7)
            .frame(minWidth: 28, minHeight: 26)
            .background(Theme.ink.opacity(configuration.isPressed ? 0.1 : hovering ? 0.05 : 0), in: RoundedRectangle(cornerRadius: 6))
            .contentShape(Rectangle())
            .onHover { hovering = $0 }
    }
}
