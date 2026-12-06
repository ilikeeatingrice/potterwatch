import PotterwatchAppCore
import QuartzCore
import SwiftUI
import UIKit

// Motion hooks (design section 10.4). Every number comes from `MotionSpec` (PotterwatchAppCore),
// which copies the CSS of the approved mockups and decides Reduce Motion in one place.

extension View {
    /// A row that rises 10 pt and fades in when its screen opens. `index` orders the rows:
    /// row n starts n × 0.06 s after the first. Rows from index 10 on, and rows that scroll
    /// into view later, appear at once (`RiseSchedule`).
    func riseIn(index: Int) -> some View {
        modifier(RiseIn(index: index))
    }

    /// A button that shrinks to 94 % while pressed.
    func pressScale() -> some View {
        modifier(PressScale())
    }

    /// The player cover drifting up 5 pt and back over 7 s.
    func drift() -> some View {
        modifier(Drift())
    }
}

/// SwiftUI curves made from the CSS ones in `MotionSpec`.
enum MotionCurve {
    /// `cubic-bezier(.2,.7,.2,1)` over `duration` seconds: `rise` and `grow`.
    static func entrance(duration: Double) -> Animation {
        let c = MotionSpec.entranceCurve
        return .timingCurve(c.x1, c.y1, c.x2, c.y2, duration: duration)
    }

    /// `transform .15s ease`: the button press.
    static var press: Animation {
        let c = MotionSpec.pressCurve
        return .timingCurve(c.x1, c.y1, c.x2, c.y2, duration: MotionSpec.pressDuration)
    }

    /// The time the loops (bars, drift, dot) read. A monotonic clock, in seconds.
    static func seconds(_ date: Date) -> Double {
        date.timeIntervalSinceReferenceDate
    }
}

/// The one schedule all screens share (see `RiseSchedule`). A row that appears asks here; the
/// clock collects every row of the same layout pass and answers them together on the next turn
/// of the main thread, because SwiftUI calls their `onAppear` in no fixed order.
@MainActor
private enum RiseClock {
    private static var schedule = RiseSchedule()
    private static var waiting: [(index: Int, answer: (Double?) -> Void)] = []

    static func ask(index: Int, answer: @escaping (Double?) -> Void) {
        waiting.append((index, answer))
        guard waiting.count == 1 else { return }
        Task { @MainActor in
            let batch = waiting
            waiting = []
            let delays = schedule.admit(batch.map(\.index), now: CACurrentMediaTime())
            for (row, delay) in zip(batch, delays) { row.answer(delay) }
        }
    }
}

private struct RiseIn: ViewModifier {
    let index: Int
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Nil until the row first appears; false while it waits below its place; true in place.
    @State private var risen: Bool?

    func body(content: Content) -> some View {
        let down = risen == false
        content
            .opacity(down ? 0 : 1)
            .offset(y: down ? MotionSpec.riseDistance : 0)
            .onAppear {
                guard risen == nil else { return }
                guard MotionSpec.allows(.rise, reduceMotion: reduceMotion) else {
                    risen = true
                    return
                }
                // Hidden for the one frame until the clock answers.
                risen = false
                RiseClock.ask(index: index) { delay in
                    guard let delay else {
                        risen = true
                        return
                    }
                    withAnimation(MotionCurve.entrance(duration: MotionSpec.riseDuration).delay(delay)) {
                        risen = true
                    }
                }
            }
    }
}

private struct PressScale: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pressed = false

    func body(content: Content) -> some View {
        let on = MotionSpec.allows(.press, reduceMotion: reduceMotion)
        content
            .scaleEffect(on && pressed ? MotionSpec.pressScale : 1)
            .animation(MotionCurve.press, value: pressed)
            .gesture(PressWatcher { pressed = $0 })
    }
}

/// Watches a finger on the button without ever taking part: it never recognizes, so the
/// button keeps its tap and the list keeps its scroll. A SwiftUI gesture beside the button
/// (a long press or a drag) took the tap away from a scroll that started on a play button.
private struct PressWatcher: UIGestureRecognizerRepresentable {
    var onChange: (Bool) -> Void

    func makeUIGestureRecognizer(context: Context) -> TouchWatcher {
        let watcher = TouchWatcher()
        watcher.cancelsTouchesInView = false
        watcher.delaysTouchesBegan = false
        watcher.delaysTouchesEnded = false
        return watcher
    }

    func updateUIGestureRecognizer(_ recognizer: TouchWatcher, context: Context) {
        recognizer.onChange = onChange
    }
}

/// Reports "pressed" from the first touch until the finger lifts, leaves, or moves more than
/// 10 pt (a scroll). It stays in the `possible` state the whole time and fails at the end.
private final class TouchWatcher: UIGestureRecognizer {
    var onChange: (Bool) -> Void = { _ in }
    private var start: CGPoint?
    private var pressed = false

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        start = touches.first?.location(in: view?.window)
        pressed = true
        onChange(true)
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let start, let point = touches.first?.location(in: view?.window) else { return }
        if hypot(point.x - start.x, point.y - start.y) > 10 { finish() }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) { finish() }
    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) { finish() }

    /// iOS also ends the watcher by itself, with no touch call at all: when the list's scroll
    /// recognizes first, every other recognizer on that finger is failed and only `reset()` is
    /// called. Without the release here the button stayed shrunk after such a scroll (task 10:
    /// seen on Home's "Show all" line, which is as wide as the screen).
    override func reset() {
        start = nil
        release()
    }

    private func finish() {
        release()
        state = .failed
    }

    private func release() {
        guard pressed else { return }
        pressed = false
        onChange(false)
    }
}

private struct Drift: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var start = Date()

    func body(content: Content) -> some View {
        let on = MotionSpec.allows(.drift, reduceMotion: reduceMotion)
        TimelineView(.animation(minimumInterval: 1.0 / 60, paused: !on)) { context in
            content.offset(
                y: on ? MotionSpec.driftOffset(at: context.date.timeIntervalSince(start)) : 0)
        }
    }
}
