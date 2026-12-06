import PotterwatchAppCore
import SwiftUI

/// The dot beside "Saving" while an episode downloads. It blinks slowly: full, down to 25 %,
/// and back over 1.4 s (CSS `pulse`). With Reduce Motion on it stays full.
struct SavingDot: View {
    var color: Color = Theme.graphite

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let on = MotionSpec.allows(.blink, reduceMotion: reduceMotion)
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !on)) { context in
            Dot(color: color)
                .opacity(on ? MotionSpec.blinkOpacity(at: MotionCurve.seconds(context.date)) : 1)
        }
        .accessibilityHidden(true)
    }
}
