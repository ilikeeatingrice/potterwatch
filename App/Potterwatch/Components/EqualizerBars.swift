import PotterwatchAppCore
import SwiftUI

/// Three small bars next to the playing episode (design 10.4). While audio plays they rise and
/// fall out of step (CSS `eq`: 1.1 s, ease-in-out, scaleY .3 to 1, from the bottom); paused,
/// they rest at 30 %. With Reduce Motion on they stand still, raised while playing.
struct EqualizerBars: View {
    var isPlaying: Bool
    var height: CGFloat = 12
    var color: Color = Theme.graphite

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let moving = isPlaying && MotionSpec.allows(.bars, reduceMotion: reduceMotion)
        TimelineView(.animation(minimumInterval: 1.0 / 60, paused: !moving)) { context in
            let seconds = MotionCurve.seconds(context.date)
            HStack(alignment: .bottom, spacing: 2) {
                ForEach(0..<3, id: \.self) { index in
                    RoundedRectangle(cornerRadius: 2)
                        .fill(color)
                        .frame(width: 3, height: height)
                        .scaleEffect(x: 1, y: level(index, seconds: seconds, moving: moving), anchor: .bottom)
                }
            }
        }
        .frame(height: height, alignment: .bottom)
        .animation(.easeOut(duration: 0.25), value: isPlaying)
        .accessibilityHidden(true)
    }

    private func level(_ index: Int, seconds: Double, moving: Bool) -> CGFloat {
        if moving { return MotionSpec.barLevel(index, at: seconds) }
        return isPlaying ? MotionSpec.barsStill[index] : MotionSpec.barsLow
    }
}
