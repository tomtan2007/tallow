import SwiftUI

/// A slim bar. Drag it to set a time; it empties as the timer runs.
struct TimeBar: View {
    let seconds: TimeInterval
    let scale: TimeInterval
    let color: Color
    let editable: Bool
    let onSet: (Int) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @FocusState private var focused: Bool
    @State private var hovering = false
    @State private var dragging = false

    private var thick: Bool { editable && (hovering || dragging || focused) }

    var body: some View {
        GeometryReader { geo in
            let width = geo.size.width
            Fill(fraction: seconds / scale, color: color)
            .frame(height: thick ? 14 : 10)
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { value in
                    dragging = true
                    onSet(min(60, max(1, Int((value.location.x / width * 60).rounded()))) * 60)
                }
                .onEnded { _ in dragging = false }, isEnabled: editable)
        }
        .frame(height: 24)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: thick)
        .onHover { hovering = $0 }
        .focusable(editable)
        .focused($focused)
        .focusEffectDisabled()
        .overlay {
            if focused && editable {
                Capsule().stroke(Theme.ink, lineWidth: 1.5).padding(.horizontal, -3).padding(.vertical, 3)
            }
        }
        .onMoveCommand { direction in
            switch direction {
            case .right, .up: step(1)
            case .left, .down: step(-1)
            default: break
            }
        }
        .accessibilityElement()
        .accessibilityLabel(editable ? "Timer length" : "Time left")
        .accessibilityValue(Duration.seconds(seconds.rounded(.up)).formatted(.units(allowed: [.hours, .minutes, .seconds], width: .wide)))
        .accessibilityAdjustableAction { if editable { step($0 == .increment ? 5 : -5) } }
        .help(editable ? "Drag to set up to an hour" : "")
    }

    private func step(_ minutes: Int) {
        onSet(min(1440, max(1, Int((seconds / 60).rounded()) + minutes)) * 60)
    }
}

/// Pastel up to a fine black edge, so the level stays easy to read.
struct Fill: View {
    let fraction: Double
    let color: Color

    var body: some View {
        GeometryReader { geo in
            let level = max(0, min(1, fraction)) * geo.size.width
            ZStack(alignment: .leading) {
                Theme.track
                color.frame(width: level)
                if fraction > 0 && fraction < 0.995 {
                    Theme.ink.frame(width: 2).offset(x: max(0, level - 2))
                }
            }
            .clipShape(Capsule())
        }
    }
}
