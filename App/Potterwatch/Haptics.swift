import UIKit

/// The light tap on play and pause (design section 10.4). `AppModel.play(_:)` and
/// `AppModel.togglePlayback()` call it, so every play and pause button on every screen taps,
/// and the lock screen and headset (which call the player directly) do not. Reduce Motion does
/// not turn it off; the system's own "System Haptics" switch does.
enum Haptics {
    @MainActor private static let light = UIImpactFeedbackGenerator(style: .light)

    @MainActor
    static func tap() {
        light.impactOccurred()
        // Wakes the Taptic Engine for the next tap, which often follows soon (pause, play).
        light.prepare()
    }
}
