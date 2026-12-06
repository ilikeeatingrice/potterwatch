import PotterwatchAppCore
import SwiftUI

/// A thin progress line on a hairline track. When it first appears, the filled part draws in
/// from the left: from 15 % of its length to all of it in 1 s (CSS `grow`). With Reduce Motion
/// on it is drawn at once.
struct ProgressLine: View {
    var fraction: Double
    var height: CGFloat = 3
    var rounded = true
    var track: Color = Theme.hairline
    var fill: Color = Theme.graphite

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Nil until the line first appears; then whether it has drawn in.
    @State private var grown: Bool?

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: rounded ? 2 : 0).fill(track)
                RoundedRectangle(cornerRadius: rounded ? 2 : 0)
                    .fill(fill)
                    .frame(width: proxy.size.width * min(max(fraction, 0), 1))
                    .scaleEffect(x: grown == false ? MotionSpec.growFrom : 1, anchor: .leading)
            }
        }
        .frame(height: height)
        .accessibilityHidden(true)
        .onAppear {
            guard grown == nil else { return }
            guard MotionSpec.allows(.grow, reduceMotion: reduceMotion) else {
                grown = true
                return
            }
            grown = false
            withAnimation(MotionCurve.entrance(duration: MotionSpec.growDuration)) {
                grown = true
            }
        }
    }
}
