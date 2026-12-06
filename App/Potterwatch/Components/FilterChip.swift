import SwiftUI

/// A filter chip (mockup `Show.dc.html`): graphite with a check mark when on. The mockup shows
/// only the selected chip; off is the same shape with a graphite outline.
struct FilterChip: View {
    var title: String
    var isOn: Bool
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if isOn {
                    CheckGlyph()
                        .stroke(Theme.white, style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
                        .frame(width: 13, height: 13)
                }
                Text(title)
                    .font(Theme.font(13, .semibold, relativeTo: .footnote))
            }
            .foregroundStyle(isOn ? Theme.white : Theme.graphite)
            .padding(.horizontal, 14)
            .frame(minHeight: 44)
            .background {
                if isOn {
                    Capsule().fill(Theme.graphite)
                } else {
                    Capsule().strokeBorder(Theme.graphite, lineWidth: 1.5)
                }
            }
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .pressScale()
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}
