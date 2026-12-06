import SwiftUI

/// Round play or pause button (design 10.3): outlined for play, filled graphite for pause.
struct RoundPlayButton: View {
    enum Surface { case light, dark }

    var isPlaying: Bool
    var diameter: CGFloat = 44
    var playIcon: CGFloat = 16
    var pauseIcon: CGFloat = 18
    var surface: Surface = .light
    var raised = false
    var label: String
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack {
                if isPlaying {
                    Circle().fill(surface == .light ? Theme.graphite : Theme.white)
                    PauseGlyph()
                        .fill(surface == .light ? Theme.white : Theme.graphite)
                        .frame(width: pauseIcon, height: pauseIcon)
                } else {
                    Circle().strokeBorder(surface == .light ? Theme.graphite : Theme.white, lineWidth: 1.5)
                    PlayGlyph()
                        .fill(surface == .light ? Theme.graphite : Theme.white)
                        .frame(width: playIcon, height: playIcon)
                }
            }
            .frame(width: diameter, height: diameter)
            .contentShape(Circle())
            .shadow(color: raised && isPlaying ? Theme.shadowInk.opacity(0.25) : .clear, radius: 10, y: 10)
        }
        .buttonStyle(.plain)
        .pressScale()
        .accessibilityLabel(label)
    }
}
