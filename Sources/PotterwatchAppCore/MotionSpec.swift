import Foundation

/// A CSS timing curve, `cubic-bezier(x1, y1, x2, y2)`. `value(at:)` maps the share of time gone
/// (0 to 1) to the share of the change done (0 to 1), as a browser does.
public struct CubicBezier: Equatable, Sendable {
    public let x1: Double, y1: Double, x2: Double, y2: Double

    public init(_ x1: Double, _ y1: Double, _ x2: Double, _ y2: Double) {
        self.x1 = x1
        self.y1 = y1
        self.x2 = x2
        self.y2 = y2
    }

    /// CSS `ease-in-out`. SwiftUI's `.easeInOut` is the same curve.
    public static let easeInOut = CubicBezier(0.42, 0, 0.58, 1)
    /// CSS `ease`.
    public static let ease = CubicBezier(0.25, 0.1, 0.25, 1)

    public func value(at time: Double) -> Double {
        let x = min(max(time, 0), 1)
        if x == 0 || x == 1 { return x }
        // Solve bezierX(t) = x by bisection (monotonic in t for 0 <= x1, x2 <= 1), then
        // return bezierY(t).
        var low = 0.0, high = 1.0, t = x
        for _ in 0..<40 {
            t = (low + high) / 2
            if Self.bezier(t, x1, x2) < x { low = t } else { high = t }
        }
        return Self.bezier(t, y1, y2)
    }

    private static func bezier(_ t: Double, _ p1: Double, _ p2: Double) -> Double {
        let u = 1 - t
        return 3 * u * u * t * p1 + 3 * u * t * t * p2 + t * t * t
    }
}

/// Every number of the app's motion (design 10.4), copied from the CSS of the approved mockups
/// (`docs/mockups/*.dc.html`), and the Reduce Motion rule. The views read these through
/// `Motion.swift` and the three animated components; nothing else holds a motion number.
public enum MotionSpec {
    /// The motions of design 10.4.
    public enum Kind: CaseIterable, Sendable {
        /// Rows rise and fade in when a screen opens (`riseIn(index:)`).
        case rise
        /// Progress lines draw from the left (`ProgressLine`).
        case grow
        /// The three bars rise and fall while audio plays (`EqualizerBars`).
        case bars
        /// The player cover drifts up and down (`drift()`).
        case drift
        /// The "Saving" dot blinks (`SavingDot`).
        case blink
        /// Buttons shrink while pressed (`pressScale()`).
        case press
    }

    /// The one place that decides Reduce Motion (design 10.4): with the setting on, no motion
    /// of design 10.4 runs. Rows, lines, bars, cover and dot are drawn still, as in plan 04.
    public static func allows(_ kind: Kind, reduceMotion: Bool) -> Bool {
        !reduceMotion
    }

    // MARK: rise — `@keyframes rise{from{opacity:0;transform:translateY(10px)}}`,
    // `.rise{animation:rise .6s cubic-bezier(.2,.7,.2,1) backwards}`

    /// How far a row starts below its place, in points (`translateY(10px)`).
    public static let riseDistance = 10.0
    /// `.6s`
    public static let riseDuration = 0.6
    /// The gap between two rows. The mockups use `animation-delay` steps of .06 s on Home
    /// (.08 .14 .20 .26 .32) and One show (.06 .12 .18 .24), .05 s on Shows, .12 s on the player.
    public static let riseStep = 0.06
    /// Rows from this index on appear at once: no delay, no movement. Ten rows fill the first
    /// screen of every list; the last delay is 9 × 0.06 = 0.54 s, so the cascade ends by 1.14 s.
    public static let riseCap = 10
    /// The entrance curve of `rise` and `grow`: `cubic-bezier(.2,.7,.2,1)`.
    public static let entranceCurve = CubicBezier(0.2, 0.7, 0.2, 1)

    // MARK: grow — `@keyframes grow{from{transform:scaleX(.15)}}`,
    // `.grow{transform-origin:left;animation:grow 1s cubic-bezier(.2,.7,.2,1) backwards}`

    /// The filled part starts at 15 % of its width (`scaleX(.15)`).
    public static let growFrom = 0.15
    /// `1s`
    public static let growDuration = 1.0

    // MARK: bars — `@keyframes eq{0%,100%{transform:scaleY(.3)}50%{transform:scaleY(1)}}`,
    // `animation:eq 1.1s ease-in-out infinite`, delays `0`, `-.4s`, `-.75s`

    public static let barsPeriod = 1.1
    public static let barsLow = 0.3
    public static let barsHigh = 1.0
    /// A negative CSS delay starts the loop that far in: bar 2 is 0.4 s ahead, bar 3 0.75 s.
    public static let barsLead = [0.0, 0.4, 0.75]
    /// The still bars of plan 04, drawn while playing when Reduce Motion is on.
    public static let barsStill = [0.55, 1.0, 0.75]

    /// The height of bar `index` (0, 1 or 2) as a share of the full height, `seconds` into the loop.
    public static func barLevel(_ index: Int, at seconds: Double) -> Double {
        let lead = barsLead[min(max(index, 0), barsLead.count - 1)]
        return thereAndBack(seconds + lead, period: barsPeriod, from: barsLow, to: barsHigh)
    }

    // MARK: drift — `@keyframes float{0%,100%{transform:translateY(0)}50%{transform:translateY(-5px)}}`,
    // `.float{animation:float 7s ease-in-out infinite}`

    public static let driftDistance = 5.0
    public static let driftPeriod = 7.0

    /// The cover's vertical offset in points, `seconds` after the player opened (0 to −5).
    public static func driftOffset(at seconds: Double) -> Double {
        thereAndBack(seconds, period: driftPeriod, from: 0, to: -driftDistance)
    }

    // MARK: blink — `@keyframes pulse{0%,100%{opacity:1}50%{opacity:.25}}`,
    // `.pulse{animation:pulse 1.4s ease-in-out infinite}`

    public static let blinkPeriod = 1.4
    public static let blinkLow = 0.25

    /// The dot's opacity `seconds` into the loop (1 to 0.25 and back).
    public static func blinkOpacity(at seconds: Double) -> Double {
        thereAndBack(seconds, period: blinkPeriod, from: 1, to: blinkLow)
    }

    // MARK: press — `button{transition:transform .15s ease}button:active{transform:scale(.94)}`

    public static let pressScale = 0.94
    public static let pressDuration = 0.15
    public static let pressCurve = CubicBezier.ease

    // MARK: Loops

    /// A CSS loop with keyframes `0%,100% {from} 50% {to}` and `ease-in-out`: the curve runs
    /// once from `from` to `to` in the first half of the period and once back in the second.
    public static func thereAndBack(_ seconds: Double, period: Double, from: Double, to: Double) -> Double {
        var phase = seconds.truncatingRemainder(dividingBy: period) / period
        if phase < 0 { phase += 1 }
        let half = phase < 0.5
        let progress = CubicBezier.easeInOut.value(at: half ? phase * 2 : phase * 2 - 1)
        return half ? from + (to - from) * progress : to + (from - to) * progress
    }
}

/// Which rows rise when a screen opens (design 10.4), and when. The app keeps one schedule for
/// all screens. Rows that appear in the same layout pass are admitted together, as one batch:
/// SwiftUI calls their `onAppear` in no fixed order (the build check saw index 14 before 0).
///
/// - A batch opens a screen when it holds one of a screen's first rows (index below
///   `openerLimit`) and no screen opened in the last `window` seconds. Screens open at their
///   top, so rows that scroll into view far down never open one.
/// - A row rises only if its batch comes within `window` seconds of that opening and its index
///   is below `MotionSpec.riseCap`. Its delay is `index × riseStep`.
/// - Every other row appears at once: rows far down a 3,000-episode list, rows that scroll into
///   view later, rows that come back after a reload.
public struct RiseSchedule: Sendable {
    /// Rows with an index below this can open a screen. Home's first row can be index 2 (no
    /// panel and no other Continue listening row: the first New row is `0 + 0 + 2`).
    public static let openerLimit = 3
    /// Rows of one opening appear in the same pass or the next few; 0.3 s leaves room for a
    /// slow first layout and is shorter than any scroll that reaches a new row.
    public static let window = 0.3

    public private(set) var openedAt: Double?

    public init() {}

    /// The delay before each row of a batch rises, in the batch's order, or nil for a row that
    /// must appear at once. `now` is a monotonic clock in seconds.
    public mutating func admit(_ indexes: [Int], now: Double) -> [Double?] {
        if indexes.contains(where: { $0 >= 0 && $0 < Self.openerLimit }),
           openedAt.map({ now - $0 > Self.window }) ?? true {
            openedAt = now
        }
        return indexes.map { index in
            guard index >= 0, index < MotionSpec.riseCap,
                  let openedAt, now - openedAt <= Self.window
            else { return nil }
            return Double(index) * MotionSpec.riseStep
        }
    }
}
