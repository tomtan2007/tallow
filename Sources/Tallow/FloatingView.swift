import SwiftUI
import TallowCore

/// A small countdown that stays above other windows.
struct FloatingView: View {
    static let size = CGSize(width: 132, height: 54)
    let model: AppModel
    @State private var hovering = false

    private var left: Double {
        if model.isFinished && !model.isPomodoro { return 0 }
        return model.engine.isActive && model.engine.total > 0 ? model.remaining / model.engine.total : 1
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(model.isFinished && !model.isPomodoro ? "Time’s up" : TimeText.format(model.shownSeconds))
                .font(.system(size: 22).monospacedDigit())
                .lineLimit(1).minimumScaleFactor(0.6)
                .opacity(model.isPaused ? 0.5 : 1)
            Fill(fraction: left, color: Theme.accent(for: model)).frame(height: 5).accessibilityHidden(true)
        }
        .padding(.horizontal, 14)
        .frame(width: Self.size.width, height: Self.size.height)
        .foregroundStyle(Theme.ink)
        .background(Theme.paper, in: RoundedRectangle(cornerRadius: 14))
        .overlay(alignment: .topTrailing) {
            Button { model.settings.showsFloating = false } label: {
                Image(systemName: "xmark").font(.system(size: 9, weight: .bold))
            }
            .buttonStyle(QuietButtonStyle())
            .opacity(hovering ? 1 : 0)
            .padding(3)
            .accessibilityLabel("Hide floating display")
        }
        .onHover { hovering = $0 }
    }
}
