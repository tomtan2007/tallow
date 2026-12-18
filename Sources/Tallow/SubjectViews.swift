import SwiftUI
import TallowCore

extension SubjectColor {
    var nsFill: NSColor {
        switch self {
        case .blue: NSColor(hex: 0xBFD9F7)
        case .yellow: NSColor(hex: 0xFBE7A6)
        case .lilac: NSColor(hex: 0xD9CCF5)
        case .green: NSColor(hex: 0xBFE6CF)
        case .pink: NSColor(hex: 0xF9CBD3)
        }
    }
    var nsEdge: NSColor {
        switch self {
        case .blue: NSColor(hex: 0x3F7FCB)
        case .yellow: NSColor(hex: 0xAD7F00)
        case .lilac: NSColor(hex: 0x8260CE)
        case .green: NSColor(hex: 0x2F9464)
        case .pink: NSColor(hex: 0xD4587A)
        }
    }
    var fill: Color { Color(nsColor: nsFill) }
    var edge: Color { Color(nsColor: nsEdge) }
}

extension SubjectColor {
    /// Sessions with no subject wear the same blue as the timer does without one.
    static let unsorted = SubjectColor.blue
}

extension Optional where Wrapped == Subject {
    var fill: Color { (self?.color ?? .unsorted).fill }
    var edge: Color { (self?.color ?? .unsorted).edge }
    var label: String { self?.name ?? "No subject" }
}

/// Tallow's pill in a subject's color. An image, so menus can show it too.
enum Swatch {
    static func image(_ color: SubjectColor?) -> Image {
        Image(nsImage: NSImage(size: NSSize(width: 9, height: 15), flipped: false) { _ in
            let pill = NSBezierPath(roundedRect: NSRect(x: 0.75, y: 0.75, width: 7.5, height: 13.5), xRadius: 3.75, yRadius: 3.75)
            (color ?? .unsorted).nsFill.setFill(); pill.fill()
            (color ?? .unsorted).nsEdge.setStroke(); pill.lineWidth = 1.25; pill.stroke()
            return true
        })
    }
}

/// A pill that opens the list of subjects.
struct SubjectMenu<Extra: View>: View {
    let study: StudyStore
    let selected: UUID?
    let choose: (UUID?) -> Void
    @ViewBuilder var extra: Extra

    var body: some View {
        Menu {
            Section("Subject") {
                ForEach(study.subjects) { subject in
                    Button { choose(subject.id) } label: { Label { Text(subject.name) } icon: { Swatch.image(subject.color) } }
                }
                Button { choose(nil) } label: { Label { Text("No subject") } icon: { Swatch.image(nil) } }
            }
            extra
        } label: {
            Swatch.image(study.subject(selected)?.color)
        }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
        .frame(width: 18, height: 24)
        .contentShape(Rectangle())
        .help("Subject: \(study.subject(selected).label)")
        .accessibilityLabel("Subject, \(study.subject(selected).label)")
    }
}

extension SubjectMenu where Extra == EmptyView {
    init(study: StudyStore, selected: UUID?, choose: @escaping (UUID?) -> Void) {
        self.init(study: study, selected: selected, choose: choose) { EmptyView() }
    }
}
