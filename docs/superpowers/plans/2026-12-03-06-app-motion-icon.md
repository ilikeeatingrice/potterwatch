# App Slice 3: Motion, Haptics, Icon, Final Install — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use subagent-driven-development (recommended) or executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** The last slice of the first version. The still hooks of plan 04 get their motion (rows rise in, progress lines draw in, the three bars move, the player cover drifts, the "Saving" dot blinks, buttons shrink while pressed), play and pause give a light haptic tap, Reduce Motion turns every motion off, the screens survive large system text, the app gets its icon (the round glasses), and a signed build goes on the owner's phone for his final check.

**Architecture:** Every motion number and the Reduce Motion rule live in one pure type, `MotionSpec`, in the package target `PotterwatchAppCore`, next to `RiseSchedule` (which rows rise, and when). Both are tested with `swift test` on the Mac. The app side fills the hooks plan 04 ships without changing their names or initialisers: `Motion.swift` (`riseIn(index:)`, `pressScale()`, `drift()`), `Haptics.swift` and the components `EqualizerBars`, `ProgressLine`, `SavingDot`. Loops (bars, drift, dot) are drawn by `TimelineView(.animation)` from `MotionSpec`'s curves; entrances (rows, lines) and the press use SwiftUI animations with the mockups' timing curves. The icon PNG is rendered from `docs/icon/icon-1024.svg` by a small AppKit script and lives in a new asset catalog. Two text-size fixes touch `Theme.swift` and `PlayerView.swift`. Everything that only eyes can judge is checked with simulator screenshots and a screen recording, then on the phone by the owner.

**Tech Stack:** Swift 6 language mode with complete strict concurrency, SwiftUI (`TimelineView`, `withAnimation`, `UIGestureRecognizerRepresentable`), UIKit (`UIImpactFeedbackGenerator`), AppKit and ImageIO (icon script, Mac only), Swift Testing for the package, XCTest for UI tests, XcodeGen 2.49, Xcode 27.2, iOS 26 minimum (iOS 27.2 simulator).

**Spec:** `docs/superpowers/specs/2026-12-03-potterwatch-design.md`, sections 10.2 (text scales), 10.4, 10.5, 12.3 (phone part), 13, 14 (the font risk). **Contract:** `docs/superpowers/plans/app-architecture.md`, sections 5, 6 row 06, 8. **Plan 04:** `2026-12-03-04-app-play.md`, Tasks 7 to 9 (the code this plan changes).

## Global Constraints

- Run every command from the repository root unless a step says `cd App`.
- Plans 04 and 05 are built and merged before this plan starts. This plan names only files plan 04 creates. It does not read or edit plan 05's files (`SettingsView`, `AddShowSheet`, the `Platform/` adapters of plan 05); they call the same hooks and get the motion for free.
- **No view is edited for motion.** Motion lives only in `Motion.swift`, `Haptics.swift` and the three components, as the contract says. The hooks keep their names and initialisers exactly: `riseIn(index:)`, `pressScale()`, `drift()`, `Haptics.tap()`, `EqualizerBars(isPlaying:height:color:)`, `ProgressLine(fraction:height:rounded:track:fill:)`, `SavingDot(color:)`.
- The only other app edits are the two text-size fixes of Task 4 (an anchored edit in `Theme.swift`, an anchored edit in `Views/PlayerView.swift`) and the project spec of Task 5. Each is written as "Old text" and "New text"; the old text must occur exactly once. Plan 05 does not touch these lines.
- Swift 6 language mode, `SWIFT_STRICT_CONCURRENCY: complete`. Native SwiftUI and UIKit only; no third-party library.
- The look is locked: graphite `#4B4A45`, ground `#EDEDE8`, no accent colour, no pure black. Motion is subtle. Every number comes from the CSS of `docs/mockups/*.dc.html` (the table in Task 1 names the rule for each).
- Reduce Motion is decided in one place, `MotionSpec.allows(_:reduceMotion:)`. With the setting on, no motion of design 10.4 runs; the screens look like plan 04's still screens. The haptic tap stays (it is not motion).
- Long lists: a show can have 3,000 episodes. Rows from index 10 on never move or wait, and a row that scrolls into view later appears at once (`RiseSchedule`, Task 1).
- Tests: Swift Testing (`@Suite`, `@Test`) for the package; XCTest for UI tests. No test uses the network, the real iCloud folder or `Date()`; `RiseSchedule` takes its clock as a parameter.
- Simulator work uses its own simulator, so the plan 04 and 05 sessions keep theirs: Task 3 Step 1 creates `PW06 iPhone 17`. Simulator builds and UI tests use `CODE_SIGNING_ALLOWED=NO`.
- Signing: the team id comes only from the environment variable `DEVELOPMENT_TEAM`, read from Xcode's settings, as in plan 04 Task 9. Never write it, an Apple account name or an email into any file.
- Never create or write anything under `~/Library/Mobile Documents/` from a build or test step.
- Write every deviation from this plan into `docs/superpowers/plans/deviations-06.md` (task, what the plan said, what was done, why) and commit it with its task.

## What needs the owner

- Nothing until Task 6. Xcode is signed in and the phone trusts this Mac since plan 04.
- Task 6 Step 2: the phone connected by cable (or on the same Wi-Fi with "Connect via network"), unlocked, Developer Mode on.
- Task 6 Step 4: about 20 minutes with the phone to work through the checklist at the end of this plan, and the canvas link of design section 10 open on the Mac for the font comparison.

## Contract changes this plan needs

The planning session applies these to `app-architecture.md`.

1. **Two text-size edits outside the hook files.** Contract section 5 says plan 06 changes only `Motion.swift`, `Haptics.swift` and the three components. The text-size pass (contract section 6 row 06) found two breaks that no hook can fix: One show's 34 pt date column breaks "NOV" into "NO V" at large text, and the player runs off the top of the screen at accessibility sizes. The fixes edit `Theme.swift` (`pwText` keeps two styles on one line) and `Views/PlayerView.swift` (the cover gives up its room first). Plan 05 touches neither.
2. **New public types in `PotterwatchAppCore`:** `CubicBezier`, `MotionSpec` (with `MotionSpec.Kind`), `RiseSchedule`. They are pure and placed by the contract's rule (section 2: code that can run on the Mac goes in `PotterwatchAppCore` and gets unit tests).
3. **New files:** `App/PotterwatchUITests/PressTests.swift`, `App/PotterwatchUITests/ScreenTourTests.swift` (skips unless asked), `scripts/make-app-icon.swift`, `App/Potterwatch/Resources/Assets.xcassets/` (the icon; contract section 8 item 7 already gives it to plan 06).
4. **Reduce Motion and screen changes.** Design 10.4 says screens change with a plain cross-fade. The screens change by a `NavigationStack` push and a full-screen cover; SwiftUI offers no cross-fade for either. iOS itself cross-fades both when the system setting "Prefer Cross-Fade Transitions" (under Reduce Motion) is on: the build check saw this in the simulator. With Reduce Motion on and that setting off, iOS 27.2 still slides. Tabs switch at once in every case. This plan keeps iOS's own transitions and puts both settings in the owner's checklist; it adds no code for screen changes.

## File map

| File | Task | Responsibility |
| --- | --- | --- |
| `Sources/PotterwatchAppCore/MotionSpec.swift` | 1 | `CubicBezier`, `MotionSpec` (every motion number, the loops, the Reduce Motion rule), `RiseSchedule` |
| `Tests/PotterwatchAppCoreTests/MotionSpecTests.swift` | 1 | 10 tests: CSS numbers, curves, loops, Reduce Motion, the row schedule |
| `App/Potterwatch/Motion.swift` | 2 | `riseIn(index:)`, `pressScale()`, `drift()`, `MotionCurve`, the shared rise clock, the press watcher |
| `App/Potterwatch/Haptics.swift` | 2 | `Haptics.tap()`: a light impact |
| `App/Potterwatch/Components/EqualizerBars.swift`, `ProgressLine.swift`, `SavingDot.swift` | 2 | The three animated components |
| `App/PotterwatchUITests/PressTests.swift` | 2 | A drag that starts on a play button does not play; a tap does |
| `App/PotterwatchUITests/ScreenTourTests.swift` | 3 | A walk through the four screens with screenshots (runs only when asked) |
| `App/Potterwatch/Theme.swift` (edit), `App/Potterwatch/Views/PlayerView.swift` (edit) | 4 | The two text-size fixes |
| `scripts/make-app-icon.swift` | 5 | Renders the icon SVG to a 1024 px PNG without alpha |
| `App/Potterwatch/Resources/Assets.xcassets/` | 5 | The asset catalog with `AppIcon` |
| `App/project.yml` (edit) | 5 | Uses `AppIcon`; version 1.0, build 6 |
| `docs/superpowers/plans/README.md` (edit), `docs/first-version-done.md` | 7 | Status; what the first version does and how to reinstall it |

Test counts (measured on a scratch copy of `main` with plan 04 applied, before plan 05): the package has 265 tests (95 core, 97 tool, 73 app core). This plan adds 10, all in `PotterwatchAppCoreTests`: 275 plus whatever plan 05 added. The UI test target goes from 1 test (resume) to 3 (resume, press, tour); the tour is skipped unless asked, so a normal run reports 2 passed and 1 skipped.

---

### Task 1: `MotionSpec` and `RiseSchedule`, test first

**Files:**
- Create: `Sources/PotterwatchAppCore/MotionSpec.swift`
- Test: `Tests/PotterwatchAppCoreTests/MotionSpecTests.swift`

**Interfaces:**
- Consumes: nothing (Foundation only).
- Produces:
  - `public struct CubicBezier: Equatable, Sendable { init(_ x1:_ y1:_ x2:_ y2:); x1, y1, x2, y2; func value(at: Double) -> Double; static let easeInOut, ease }`
  - `public enum MotionSpec` with `enum Kind { rise, grow, bars, drift, blink, press }`, `static func allows(_ kind: Kind, reduceMotion: Bool) -> Bool`, the constants below, `static func barLevel(_ index: Int, at seconds: Double) -> Double`, `driftOffset(at:)`, `blinkOpacity(at:)`, `thereAndBack(_:period:from:to:)`
  - `public struct RiseSchedule: Sendable { static let openerLimit = 3; static let window = 0.3; var openedAt: Double? { get }; init(); mutating func admit(_ indexes: [Int], now: Double) -> [Double?] }`

Where each number comes from (the `<style>` blocks of `docs/mockups/Main.dc.html`, `Shows.dc.html`, `Show.dc.html`, `Player.dc.html`):

| `MotionSpec` | Value | CSS rule |
| --- | --- | --- |
| `riseDistance`, `riseDuration` | 10 pt, 0.6 s | `@keyframes rise{from{opacity:0;transform:translateY(10px)}}`, `.rise{animation:rise .6s cubic-bezier(.2,.7,.2,1) backwards}` |
| `entranceCurve` | `CubicBezier(0.2, 0.7, 0.2, 1)` | the `cubic-bezier(.2,.7,.2,1)` of `.rise` and `.grow` |
| `riseStep` | 0.06 s | the inline `animation-delay` steps: Home .08 .14 .20 .26 .32, One show .06 .12 .18 .24, Shows .05 apart, Player 0 and .12. The hook receives only an index, so one step serves all screens; 0.06 is the step of Home and One show. |
| `riseCap` | 10 | not in the CSS (the mockups show 3 to 6 rows): the first screen of every list; rows from index 10 on appear at once |
| `growFrom`, `growDuration` | 0.15, 1 s | `@keyframes grow{from{transform:scaleX(.15)}}`, `.grow{transform-origin:left;animation:grow 1s cubic-bezier(.2,.7,.2,1) backwards}` |
| `barsPeriod`, `barsLow`, `barsHigh`, `barsLead` | 1.1 s, 0.3, 1.0, [0, 0.4, 0.75] | `@keyframes eq{0%,100%{transform:scaleY(.3)}50%{transform:scaleY(1)}}`, `animation:eq 1.1s ease-in-out infinite`, `transform-origin:bottom`, `nth-child(2){animation-delay:-.4s}`, `nth-child(3){animation-delay:-.75s}` |
| `barsStill` | [0.55, 1.0, 0.75] | plan 04's still bars, kept for Reduce Motion |
| `driftDistance`, `driftPeriod` | 5 pt, 7 s | `@keyframes float{0%,100%{transform:translateY(0)}50%{transform:translateY(-5px)}}`, `.float{animation:float 7s ease-in-out infinite}` (Player only) |
| `blinkPeriod`, `blinkLow` | 1.4 s, 0.25 | `@keyframes pulse{0%,100%{opacity:1}50%{opacity:.25}}`, `.pulse{animation:pulse 1.4s ease-in-out infinite}` (Home's "Saving" dot) |
| `pressScale`, `pressDuration`, `pressCurve` | 0.94, 0.15 s, `ease` | `button{transition:transform .15s ease}button:active{transform:scale(.94)}` |
| `allows(_:reduceMotion:)` | false for every kind when on | `@media (prefers-reduced-motion:reduce){*{animation:none!important;transition:none!important}}` and design 10.4 |

CSS `ease-in-out` is `cubic-bezier(.42,0,.58,1)`, the same curve as SwiftUI's `.easeInOut`. In a keyframe loop the timing function runs once per keyframe interval, so a `0%,100% / 50%` loop is the curve there and the curve back; `thereAndBack` does exactly that. A negative `animation-delay` starts the loop that far in; `barsLead` adds it to the time.

Why `RiseSchedule` exists: the hook gets only the row's index. The build check found that SwiftUI calls the rows' `onAppear` in no fixed order (one pass on One show came as 14, 8, 4, 1, 3, 18, ... 0) and that a `LazyVStack` lays out about 20 rows at once. So the app collects the rows of one layout pass and admits them together. A pass opens a screen when it holds one of the first three rows; only rows of an opening, below index 10, rise. Rows far down and rows that scroll in later appear at once.

- [ ] **Step 1: Write the failing tests**

`Tests/PotterwatchAppCoreTests/MotionSpecTests.swift`:

```swift
import Foundation
import Testing
@testable import PotterwatchAppCore

@Suite struct MotionSpecTests {
    private func near(_ a: Double, _ b: Double, _ tolerance: Double = 0.001) -> Bool {
        abs(a - b) <= tolerance
    }

    @Test func numbersMatchTheMockupCSS() {
        // rise .6s, translateY(10px), delays .06 apart; grow 1s from scaleX(.15)
        #expect(MotionSpec.riseDuration == 0.6)
        #expect(MotionSpec.riseDistance == 10)
        #expect(MotionSpec.riseStep == 0.06)
        #expect(MotionSpec.entranceCurve == CubicBezier(0.2, 0.7, 0.2, 1))
        #expect(MotionSpec.growDuration == 1.0)
        #expect(MotionSpec.growFrom == 0.15)
        // eq 1.1s ease-in-out, scaleY .3 to 1, delays 0, -.4s, -.75s
        #expect(MotionSpec.barsPeriod == 1.1)
        #expect(MotionSpec.barsLow == 0.3 && MotionSpec.barsHigh == 1.0)
        #expect(MotionSpec.barsLead == [0, 0.4, 0.75])
        // float 7s, translateY(-5px); pulse 1.4s, opacity .25; button scale(.94) over .15s ease
        #expect(MotionSpec.driftPeriod == 7 && MotionSpec.driftDistance == 5)
        #expect(MotionSpec.blinkPeriod == 1.4 && MotionSpec.blinkLow == 0.25)
        #expect(MotionSpec.pressScale == 0.94 && MotionSpec.pressDuration == 0.15)
        #expect(MotionSpec.pressCurve == .ease)
    }

    @Test func curvesBehaveLikeTheBrowser() {
        for curve in [CubicBezier.easeInOut, .ease, MotionSpec.entranceCurve] {
            #expect(curve.value(at: 0) == 0)
            #expect(curve.value(at: 1) == 1)
            #expect(curve.value(at: -1) == 0)
            #expect(curve.value(at: 2) == 1)
        }
        #expect(near(CubicBezier.easeInOut.value(at: 0.5), 0.5))
        #expect(near(CubicBezier.easeInOut.value(at: 0.25), 0.1292))
        #expect(near(CubicBezier.ease.value(at: 0.5), 0.8024))
        // The entrance curve does most of its work early: 73 % of the way after a quarter.
        #expect(near(MotionSpec.entranceCurve.value(at: 0.25), 0.7274))
        #expect(near(MotionSpec.entranceCurve.value(at: 0.5), 0.9296))
    }

    @Test func barsRiseAndFallOutOfStep() {
        #expect(near(MotionSpec.barLevel(0, at: 0), 0.3))
        #expect(near(MotionSpec.barLevel(0, at: 0.55), 1.0))
        #expect(near(MotionSpec.barLevel(0, at: 1.1), 0.3))
        #expect(near(MotionSpec.barLevel(0, at: 11.55), 1.0))
        // A negative CSS delay starts the loop that far in.
        #expect(near(MotionSpec.barLevel(1, at: 0), 0.8920))
        #expect(near(MotionSpec.barLevel(2, at: 0), 0.8071))
        for step in 0..<220 {
            let seconds = Double(step) * 0.05
            for bar in 0..<3 {
                let level = MotionSpec.barLevel(bar, at: seconds)
                #expect(level >= 0.3 - 1e-9 && level <= 1.0 + 1e-9)
            }
        }
    }

    @Test func coverDriftsFiveUpOverSevenSeconds() {
        #expect(near(MotionSpec.driftOffset(at: 0), 0))
        #expect(near(MotionSpec.driftOffset(at: 1.75), -2.5))
        #expect(near(MotionSpec.driftOffset(at: 3.5), -5))
        #expect(near(MotionSpec.driftOffset(at: 7), 0))
        #expect(near(MotionSpec.driftOffset(at: 10.5), -5))
    }

    @Test func savingDotBlinksSlowly() {
        #expect(near(MotionSpec.blinkOpacity(at: 0), 1))
        #expect(near(MotionSpec.blinkOpacity(at: 0.35), 0.625))
        #expect(near(MotionSpec.blinkOpacity(at: 0.7), 0.25))
        #expect(near(MotionSpec.blinkOpacity(at: 1.4), 1))
    }

    @Test func reduceMotionTurnsEveryMotionOff() {
        for kind in MotionSpec.Kind.allCases {
            #expect(MotionSpec.allows(kind, reduceMotion: true) == false)
            #expect(MotionSpec.allows(kind, reduceMotion: false) == true)
        }
    }

    @Test func rowsOfAnOpeningScreenRiseOneAfterAnother() {
        var schedule = RiseSchedule()
        // One layout pass, in the scrambled order SwiftUI really used.
        let order = [14, 8, 4, 1, 3, 18, 10, 5, 17, 11, 2, 19, 16, 15, 13, 9, 12, 7, 6, 0]
        let delays = schedule.admit(order, now: 100)
        for (index, delay) in zip(order, delays) {
            if index < 10 {
                #expect(delay.map { near($0, Double(index) * 0.06) } == true)
            } else {
                #expect(delay == nil)
            }
        }
        // Rows laid out a few frames later in the same opening still rise.
        #expect(schedule.admit([3], now: 100.2) != [nil])
    }

    @Test func rowsFarDownAppearAtOnce() {
        var schedule = RiseSchedule()
        let delays = schedule.admit([0, 9, 10, 2_999], now: 50)
        #expect(delays[0] == 0)
        #expect(delays[1] != nil)
        #expect(delays[2] == nil)
        #expect(delays[3] == nil)
    }

    @Test func rowsThatScrollInLaterAppearAtOnce() {
        var schedule = RiseSchedule()
        #expect(schedule.admit([0, 1], now: 10) == [0, 0.06])
        // Scrolled into view two seconds later, below the first screen.
        #expect(schedule.admit([7], now: 12) == [nil])
        #expect(schedule.admit([8, 9], now: 12.1) == [nil, nil])
        // A list that never opened a screen (no first row seen) never animates.
        var fresh = RiseSchedule()
        #expect(fresh.admit([5, 6], now: 1) == [nil, nil])
    }

    @Test func theNextScreenOpensAgain() {
        var schedule = RiseSchedule()
        #expect(schedule.admit([0], now: 10) == [0])
        // Home with no panel and no other Continue listening row starts at index 2.
        let home = schedule.admit([4, 2, 3], now: 15)
        #expect(home.map { $0 != nil } == [true, true, true])
        #expect(home[1].map { near($0, 0.12) } == true)
        // A second batch inside the window does not move the start.
        #expect(schedule.admit([0], now: 15.1) == [0])
        #expect(schedule.openedAt == 15)
    }
}
```

- [ ] **Step 2: Run the tests and watch them fail**

Run: `swift test --filter MotionSpecTests 2>&1 | grep -E "error:" | head -3`
Expected: errors such as `cannot find 'MotionSpec' in scope` and `cannot find 'RiseSchedule' in scope`.

- [ ] **Step 3: Write `MotionSpec.swift`**

`Sources/PotterwatchAppCore/MotionSpec.swift`:

```swift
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
```

- [ ] **Step 4: Run the tests and watch them pass**

Run: `swift test --filter MotionSpecTests 2>&1 | grep -E "✘|Test run with"`
Expected: `✔ Test run with 10 tests in 1 suite passed after ...`

Run: `swift test 2>&1 | grep -E "✘|Test run with"`
Expected: three lines with no `✘`. Before plan 05 the build check saw `95 tests in 12 suites`, `97 tests in 13 suites` and `83 tests in 9 suites` (the app-core line was 73 in 8 suites before this task). With plan 05 merged, the app-core line is plan 05's count plus 10.

- [ ] **Step 5: Commit**

```bash
git add Sources/PotterwatchAppCore/MotionSpec.swift Tests/PotterwatchAppCoreTests/MotionSpecTests.swift
git commit -m "feat(app-core): motion numbers from the mockups, the Reduce Motion rule and the row schedule"
```

---

### Task 2: Fill the hooks, the haptic and the three components (frontend)

**Files:**
- Modify (replace whole file): `App/Potterwatch/Motion.swift`, `App/Potterwatch/Haptics.swift`, `App/Potterwatch/Components/EqualizerBars.swift`, `App/Potterwatch/Components/ProgressLine.swift`, `App/Potterwatch/Components/SavingDot.swift`
- Test: `App/PotterwatchUITests/PressTests.swift`

**Interfaces:**
- Consumes: `MotionSpec`, `RiseSchedule`, `CubicBezier` (Task 1); `Theme`, `Dot` (plan 04).
- Produces (unchanged names and initialisers): `View.riseIn(index:)`, `View.pressScale()`, `View.drift()`, `enum Haptics { @MainActor static func tap() }`, `EqualizerBars(isPlaying:height:color:)`, `ProgressLine(fraction:height:rounded:track:fill:)`, `SavingDot(color:)`. New, app-internal: `enum MotionCurve { static func entrance(duration:) -> Animation; static var press: Animation; static func seconds(_ date: Date) -> Double }`.

How each motion is built:

| Motion | SwiftUI | Reduce Motion |
| --- | --- | --- |
| Rows rise (`riseIn`) | `opacity` 0 → 1 and `offset(y:)` 10 → 0 with `.timingCurve(0.2, 0.7, 0.2, 1, duration: 0.6).delay(index × 0.06)`; one shared `RiseSchedule` answers each layout pass on the next main-thread turn | rows appear at once |
| Lines draw (`ProgressLine`) | the fill's `scaleEffect(x:)` 0.15 → 1 from the leading edge, 1 s, same curve, on first appearance only (a fraction that changes every second is not animated) | drawn at once |
| Bars (`EqualizerBars`) | `TimelineView(.animation(minimumInterval: 1/60, paused: !playing))`, each bar `scaleEffect(y:anchor: .bottom)` = `MotionSpec.barLevel`; paused they settle to 0.3 in 0.25 s | plan 04's still bars |
| Drift (`drift()`) | `TimelineView` 1/60 s, `offset(y: MotionSpec.driftOffset)` from the moment the player opens | still |
| Dot (`SavingDot`) | `TimelineView` 1/30 s, `opacity(MotionSpec.blinkOpacity)` | full |
| Press (`pressScale()`) | `scaleEffect(0.94)` while a finger is down, `.timingCurve(0.25, 0.1, 0.25, 1, duration: 0.15)` | no scale |
| Haptic | `UIImpactFeedbackGenerator(style: .light)` from `AppModel.play(_:)` and `AppModel.togglePlayback()` | stays |

Why the press uses a UIKit recognizer: plan 04 puts `.buttonStyle(.plain)` inside the hook (`Button { } .buttonStyle(.plain).pressScale()`), and the innermost button style wins, so the hook cannot swap in a pressing `ButtonStyle`. A SwiftUI gesture beside the button does not work either: the build check tried `simultaneousGesture(LongPressGesture(...).updating(...))`, and a drag that started on a play button then played the episode and did not scroll the list. The recognizer below never recognizes; it only reports touches, so the button keeps its tap and the list keeps its scroll. `PressTests` guards this; it fails with the `LongPressGesture` version (the build check ran both).

- [ ] **Step 1: Write the press UI test first**

`App/PotterwatchUITests/PressTests.swift`:

```swift
import XCTest

/// Plan 06: `pressScale()` watches the finger on every button. It must not take the tap from the
/// button or the drag from the list. Runs in the UI test world (`-uiTestWorld`), no network.
final class PressTests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    @MainActor
    func testADragThatStartsOnAPlayButtonDoesNotPlayButATapDoes() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTestWorld", "-uiTestReset"]
        app.launch()
        app.buttons["tab.shows"].tap()
        let tile = app.buttons["show-0123456789ab"]
        XCTAssertTrue(tile.waitForExistence(timeout: 10))
        tile.tap()
        let play = app.buttons["Play Silent episode one"]
        XCTAssertTrue(play.waitForExistence(timeout: 10))

        // A drag that starts on the button is the list's, not the button's.
        play.swipeUp()
        play.swipeDown()
        Thread.sleep(forTimeInterval: 1)
        XCTAssertFalse(app.buttons["miniPlayer.open"].exists)

        // A plain tap still plays.
        XCTAssertTrue(play.waitForExistence(timeout: 5))
        play.tap()
        XCTAssertTrue(app.buttons["miniPlayer.open"].waitForExistence(timeout: 10))
    }
}
```

This test passes on plan 04's still hooks too (they take no touches); it exists to catch a press hook that steals the drag.

- [ ] **Step 2: Replace `Motion.swift`**

`App/Potterwatch/Motion.swift`:

```swift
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

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        start = touches.first?.location(in: view?.window)
        onChange(true)
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let start, let point = touches.first?.location(in: view?.window) else { return }
        if hypot(point.x - start.x, point.y - start.y) > 10 { finish() }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) { finish() }
    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) { finish() }

    override func reset() {
        start = nil
    }

    private func finish() {
        onChange(false)
        state = .failed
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
```

- [ ] **Step 3: Replace `Haptics.swift`**

`App/Potterwatch/Haptics.swift`:

```swift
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
```

`UIImpactFeedbackGenerator(style:)` is marked "to be deprecated" in the iOS 27.2 SDK in favour of `init(style:view:)`; it gives no warning today, and `tap()` has no view to pass.

- [ ] **Step 4: Replace the three components**

`App/Potterwatch/Components/EqualizerBars.swift`:

```swift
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
```

`App/Potterwatch/Components/ProgressLine.swift`:

```swift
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
```

A long list holds at most one progress line far down (the playing episode on One show; Home shows at most 20 Continue rows), so a line draws in whenever it first appears and needs no cap.

`App/Potterwatch/Components/SavingDot.swift`:

```swift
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
```

- [ ] **Step 5: Generate the project and build for the simulator and for a phone**

XcodeGen lists source files when it generates, so `PressTests.swift` is in the project only after a new `xcodegen generate`.

```bash
cd App
xcodegen generate
xcodebuild -project Potterwatch.xcodeproj -scheme Potterwatch \
  -destination 'generic/platform=iOS Simulator' -derivedDataPath build \
  CODE_SIGNING_ALLOWED=NO build 2>&1 | grep -E "error:|warning:|BUILD" | grep -v appintents | sort -u
xcodebuild -project Potterwatch.xcodeproj -scheme Potterwatch \
  -destination 'generic/platform=iOS' -derivedDataPath build \
  CODE_SIGNING_ALLOWED=NO build 2>&1 | grep -E "error:|warning:|BUILD" | grep -v appintents | sort -u
cd ..
```
Expected: `** BUILD SUCCEEDED **` twice. No Swift warning and no concurrency warning. The phone build may also print plan 04's one expected warning, `All interface orientations must be supported unless the app requires full screen.`

- [ ] **Step 6: Run the UI tests**

```bash
xcrun simctl create "PW06 iPhone 17" "iPhone 17"
cd App
xcodebuild -project Potterwatch.xcodeproj -scheme Potterwatch \
  -destination 'platform=iOS Simulator,name=PW06 iPhone 17' -derivedDataPath build \
  CODE_SIGNING_ALLOWED=NO test \
  -only-testing:PotterwatchUITests/PressTests -only-testing:PotterwatchUITests/ResumeTests \
  2>&1 | grep -E "error:|Test Case.*(passed|failed)|TEST (SUCCEEDED|FAILED)"
cd ..
```
Expected: the first command prints the new simulator's id (skip it if `xcrun simctl list devices | grep "PW06 iPhone 17"` already shows one). Then:
```
Test Case '-[PotterwatchUITests.PressTests testADragThatStartsOnAPlayButtonDoesNotPlayButATapDoes]' passed (15.204 seconds).
Test Case '-[PotterwatchUITests.ResumeTests testResumesAtTheSameSecondAfterLeavingAndAfterARelaunch]' passed (28.713 seconds).
** TEST SUCCEEDED **
```
The seconds differ from run to run. The resume test taps the play and pause buttons through `pressScale()`, so it also proves the taps still arrive.

- [ ] **Step 7: Commit**

```bash
git add App/Potterwatch/Motion.swift App/Potterwatch/Haptics.swift \
  App/Potterwatch/Components/EqualizerBars.swift App/Potterwatch/Components/ProgressLine.swift \
  App/Potterwatch/Components/SavingDot.swift App/PotterwatchUITests/PressTests.swift
git commit -m "feat(app): motion from the mockups, Reduce Motion, the haptic tap"
```

---

### Task 3: See the motion in the simulator

**Files:**
- Create: `App/PotterwatchUITests/ScreenTourTests.swift`

**Interfaces:**
- Consumes: the app (Task 2); accessibility identifiers of plan 04 (`tab.home`, `tab.shows`, `show-<id>`, `Play <title>`, `miniPlayer.open`, `miniPlayer.playPause`, `player.close`) and the label `Playback speed, ...`.
- Produces: a UI test that walks the four screens and keeps named screenshots; the motion evidence in this task.

The tour runs only with `TEST_RUNNER_PW_TOUR=1` (xcodebuild passes `TEST_RUNNER_`-prefixed variables to the test runner without the prefix). In a normal test run it reports "skipped". It uses whatever shows the simulator's app has, so a real feed is added first.

- [ ] **Step 1: Write the tour**

`App/PotterwatchUITests/ScreenTourTests.swift`:

```swift
import XCTest

/// Plan 06: a walk through the four screens that keeps screenshots, for the motion check and the
/// text-size pass. It runs only when asked (`TEST_RUNNER_PW_TOUR=1 xcodebuild test ...`), with
/// whatever shows the simulator's app has: add one with the `potterwatch` tool first.
/// The screenshots are attachments of the test result; `xcresulttool` exports them.
final class ScreenTourTests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    @MainActor
    func testTourOfTheFourScreens() throws {
        try XCTSkipUnless(
            ProcessInfo.processInfo.environment["PW_TOUR"] != nil,
            "The tour runs only with TEST_RUNNER_PW_TOUR=1.")
        let app = XCUIApplication()
        app.launch()
        XCTAssertTrue(app.buttons["tab.shows"].waitForExistence(timeout: 15))
        settle()
        snap("1-home")

        // Shows: three quick shots while the tiles rise, then the still screen.
        app.buttons["tab.shows"].tap()
        burst("2-shows")
        let tile = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'show-'")).firstMatch
        XCTAssertTrue(tile.waitForExistence(timeout: 15))
        settle()
        snap("2-shows")

        // One show: the rows rise one after another.
        tile.tap()
        burst("3-show")
        let play = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Play '")).firstMatch
        XCTAssertTrue(play.waitForExistence(timeout: 15))
        settle()
        snap("3-show")

        // Play: the row's bars move; two shots 0.3 s apart catch them at different heights.
        play.tap()
        let open = app.buttons["miniPlayer.open"]
        XCTAssertTrue(open.waitForExistence(timeout: 15))
        sleep(3)
        snap("4-show-playing-a")
        Thread.sleep(forTimeInterval: 0.3)
        snap("4-show-playing-b")

        // Player: the cover drifts; shots 3.5 s apart catch it at its lowest and highest.
        open.tap()
        XCTAssertTrue(app.buttons["player.close"].waitForExistence(timeout: 10))
        burst("5-player")
        settle()
        snap("5-player-a")
        Thread.sleep(forTimeInterval: 3.5)
        snap("5-player-b")

        // Hold the speed button for two seconds (the screen recording shows it shrink), then
        // back to Home with the episode playing.
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Playback speed'")).firstMatch
            .press(forDuration: 2)
        app.buttons["player.close"].tap()
        app.buttons["tab.home"].tap()
        settle()
        snap("6-home-playing")
        app.buttons["miniPlayer.playPause"].tap()
    }

    /// Waits until every entrance motion has ended (the last row starts at 0.54 s and takes
    /// 0.6 s; lines take 1 s).
    private func settle() {
        Thread.sleep(forTimeInterval: 1.5)
    }

    /// Three screenshots as fast as the simulator allows, right after a screen opens.
    @MainActor
    private func burst(_ name: String) {
        for shot in ["0", "1", "2"] {
            snap("\(name)-burst-\(shot)")
        }
    }

    @MainActor
    private func snap(_ name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }
}
```

- [ ] **Step 2: Put a real show into the simulator's app**

```bash
cd App
xcodegen generate
SIM=$(xcrun simctl list devices | awk -F'[()]' '/PW06 iPhone 17/ {print $2; exit}')
xcrun simctl boot "$SIM" 2>/dev/null; open -a Simulator
xcodebuild -project Potterwatch.xcodeproj -scheme Potterwatch \
  -destination "platform=iOS Simulator,id=$SIM" -derivedDataPath build \
  CODE_SIGNING_ALLOWED=NO build 2>&1 | grep -E "error:|BUILD"
xcrun simctl install "$SIM" build/Build/Products/Debug-iphonesimulator/Potterwatch.app
xcrun simctl launch "$SIM" app.potterwatch.player
sleep 3
DATA=$(xcrun simctl get_app_container "$SIM" app.potterwatch.player data)
POTTERWATCH_DIR="$DATA/Documents/PotterwatchCloud" potterwatch add https://feeds.npr.org/510289/podcast.xml
cd ..
```
Expected: `** BUILD SUCCEEDED **`, the app's process id, then `Added: Planet Money (ef15faeacb5c), ` and the number of episodes in the feed (355 on 2026-12-03).

- [ ] **Step 3: Run the tour with a screen recording**

```bash
mkdir -p /tmp/pw06 && rm -rf /tmp/pw06/tour /tmp/pw06/tour.xcresult
cd App
SIM=$(xcrun simctl list devices | awk -F'[()]' '/PW06 iPhone 17/ {print $2; exit}')
xcrun simctl io "$SIM" recordVideo --codec h264 --force /tmp/pw06/tour.mp4 &
REC=$!
sleep 1
TEST_RUNNER_PW_TOUR=1 xcodebuild -project Potterwatch.xcodeproj -scheme Potterwatch \
  -destination "platform=iOS Simulator,id=$SIM" -derivedDataPath build \
  -resultBundlePath /tmp/pw06/tour.xcresult CODE_SIGNING_ALLOWED=NO test \
  -only-testing:PotterwatchUITests/ScreenTourTests \
  2>&1 | grep -E "error:|Test Case.*(passed|failed|skipped)|TEST (SUCCEEDED|FAILED)"
kill -INT $REC
cd ..
xcrun xcresulttool export attachments --path /tmp/pw06/tour.xcresult --output-path /tmp/pw06/tour
python3 -I - /tmp/pw06/tour <<'PY'
import json, os, sys
d = sys.argv[1]
for test in json.load(open(os.path.join(d, "manifest.json"))):
    for a in test["attachments"]:
        name = a["suggestedHumanReadableName"].split("_0_")[0] + ".png"
        os.rename(os.path.join(d, a["exportedFileName"]), os.path.join(d, name))
print(len([f for f in os.listdir(d) if f.endswith(".png")]), "screenshots")
PY
```
Expected: `... ScreenTourTests testTourOfTheFourScreens]' passed (...)`, `** TEST SUCCEEDED **`, then `17 screenshots`. `/tmp/pw06/tour/` holds `1-home.png` to `6-home-playing.png` and `/tmp/pw06/tour.mp4` the recording.

- [ ] **Step 4: Look at the screenshots and the recording**

Open the screenshots (`open /tmp/pw06/tour/*.png`) and the recording (`open /tmp/pw06/tour.mp4`; step through frame by frame with the arrow keys in QuickTime). The builder must see each of these; write any miss into `deviations-06.md` and fix it before the commit:

1. `3-show-burst-0.png` against `3-show.png`: in the burst shot the lower rows are fainter and a little lower than in the settled shot (the first screenshot comes about 0.4 s after the tap, so the top rows are already in place). In the recording, when One show opens, the rows come up one after another, top first, in about one second, while the header and the sort switch arrive with the first row.
2. `2-shows-burst-*.png` and the recording: the cover tiles rise and fade in, left to right.
3. `4-show-playing-a.png` against `-b.png`: the three bars beside "Playing" stand at different heights in the two shots; nothing else moves except the time.
4. `5-player-a.png` against `-b.png`: the cover sits about 5 pt (15 pixels in the screenshot) higher or lower in one than in the other.
5. In the recording, while the test holds the speed button (the last seconds in the player): the speed text is slightly smaller (94 %) and dimmer (the plain button style of plan 04) than before, and returns when released.
6. In the recording, every progress line (the playing row, the mini bar's line, the scrubber) draws in from the left when its screen opens.
7. Nothing moves that the design does not name: covers, titles and the tab bar stand still once in place.

A pixel check for items 3 and 4, if eyes are unsure:

```bash
cat > /tmp/pw06/diffbox.swift <<'EOF'
// Prints where two screenshots differ.
import AppKit
func pixels(_ path: String) -> ([UInt8], Int, Int) {
    let image = NSImage(contentsOfFile: path)!.cgImage(forProposedRect: nil, context: nil, hints: nil)!
    let context = CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8,
        bytesPerRow: image.width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
        bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
    let data = context.data!.assumingMemoryBound(to: UInt8.self)
    return (Array(UnsafeBufferPointer(start: data, count: image.width * image.height * 4)), image.width, image.height)
}
let (a, width, height) = pixels(CommandLine.arguments[1])
let (b, _, _) = pixels(CommandLine.arguments[2])
var count = 0, minX = width, minY = height, maxX = -1, maxY = -1
for y in 0..<height { for x in 0..<width {
    let i = (y * width + x) * 4
    if (0..<3).contains(where: { abs(Int(a[i + $0]) - Int(b[i + $0])) > 24 }) {
        count += 1; minX = min(minX, x); maxX = max(maxX, x); minY = min(minY, y); maxY = max(maxY, y)
    }
}}
print(count == 0 ? "identical" : "\(count) pixels differ, x \(minX)...\(maxX), y \(minY)...\(maxY)")
EOF
swift /tmp/pw06/diffbox.swift /tmp/pw06/tour/5-player-a.png /tmp/pw06/tour/5-player-b.png
swift /tmp/pw06/diffbox.swift /tmp/pw06/tour/4-show-playing-a.png /tmp/pw06/tour/4-show-playing-b.png
```
Expected (the build check on an iPhone 17 simulator, 1206 × 2622 screenshots): the player pair differs over a large box that covers the cover (about `165000 pixels differ, x 84...1057, y 399...1651`); the One show pair differs in a few hundred pixels (the bars and the time).

- [ ] **Step 5: The same tour with Reduce Motion on**

The simulator has no Reduce Motion switch in `simctl ui`; the setting is a default of the accessibility domain. The second key is iOS's "Prefer Cross-Fade Transitions".

```bash
SIM=$(xcrun simctl list devices | awk -F'[()]' '/PW06 iPhone 17/ {print $2; exit}')
xcrun simctl spawn "$SIM" defaults write com.apple.Accessibility ReduceMotionEnabled -bool true
xcrun simctl spawn "$SIM" defaults write com.apple.Accessibility ReduceMotionReduceSlideTransitionsPreference -bool true
```
Then run Step 3 again with `/tmp/pw06/still` and `/tmp/pw06/still.xcresult` and `/tmp/pw06/still.mp4` in place of `tour`, and:

```bash
swift /tmp/pw06/diffbox.swift /tmp/pw06/still/5-player-a.png /tmp/pw06/still/5-player-b.png
swift /tmp/pw06/diffbox.swift /tmp/pw06/still/4-show-playing-a.png /tmp/pw06/still/4-show-playing-b.png
swift /tmp/pw06/diffbox.swift /tmp/pw06/still/3-show-burst-0.png /tmp/pw06/still/3-show.png
```
Expected: the player pair differs only in a thin band at the time labels (the build check saw `y 1543...1651`); the other two print `identical`. In `still.mp4`, One show and the player arrive with a cross-fade, not a slide; the bars stand still; the cover stands still. Turn both settings off again:

```bash
xcrun simctl spawn "$SIM" defaults write com.apple.Accessibility ReduceMotionEnabled -bool false
xcrun simctl spawn "$SIM" defaults write com.apple.Accessibility ReduceMotionReduceSlideTransitionsPreference -bool false
```

- [ ] **Step 6: A 3,000-episode show**

Serve a made-up feed with 3,000 episodes from this Mac (the simulator reaches `localhost`, and plain `http` to `localhost` loaded in the build check), add it, open it and scroll:

```bash
mkdir -p /tmp/pw06/feed
python3 -I - <<'PY'
import datetime
items = []
base = datetime.datetime(2026, 12, 1, 10)
for i in range(3000):
    day = (base - datetime.timedelta(days=i)).strftime("%a, %d %b %Y %H:%M:%S +0000")
    items.append(f'<item><title>Long list episode {3000 - i}</title><guid>big-{i}</guid>'
                 f'<pubDate>{day}</pubDate><enclosure url="https://example.invalid/{i}.mp3" '
                 f'type="audio/mpeg" length="1000"/><itunes:duration>1800</itunes:duration></item>')
open("/tmp/pw06/feed/big.xml", "w").write(
    '<?xml version="1.0" encoding="UTF-8"?><rss version="2.0" '
    'xmlns:itunes="http://www.itunes.com/dtds/podcast-1.0.dtd"><channel>'
    '<title>Three Thousand Test</title>' + "".join(items) + '</channel></rss>')
PY
(cd /tmp/pw06/feed && python3 -m http.server 8765 --bind 127.0.0.1 > /dev/null 2>&1 &)
sleep 1
SIM=$(xcrun simctl list devices | awk -F'[()]' '/PW06 iPhone 17/ {print $2; exit}')
DATA=$(xcrun simctl get_app_container "$SIM" app.potterwatch.player data)
POTTERWATCH_DIR="$DATA/Documents/PotterwatchCloud" potterwatch add http://localhost:8765/big.xml
xcrun simctl launch --terminate-running-process "$SIM" app.potterwatch.player
```
Expected: `Added: Three Thousand Test (cbddf759c6d9), 3000 episodes in the feed.` In the simulator, open Shows (pull down once if the tile is missing), tap "Three Thousand Test", and flick the list up several times. Expected: the screen opens as fast as Planet Money's, the first rows rise as in Step 4, and rows further down appear at once while scrolling, with no blank rows waiting to rise. Then remove the test show and stop the server:

```bash
POTTERWATCH_DIR="$DATA/Documents/PotterwatchCloud" potterwatch remove "Three Thousand Test"
pkill -f "http.server 8765 --bind [1]27.0.0.1"
```
Expected: `Removed: Three Thousand Test (cbddf759c6d9).`

- [ ] **Step 7: Commit**

```bash
git add App/PotterwatchUITests/ScreenTourTests.swift
git commit -m "test(app): screen tour with screenshots for the motion and text-size checks"
```

---

### Task 4: Text size (frontend)

**Files:**
- Modify: `App/Potterwatch/Theme.swift` (the `pwText` extension only)
- Modify: `App/Potterwatch/Views/PlayerView.swift` (the cover only)

**Interfaces:**
- Consumes: `Theme.Text`, `CoverView`, `drift()`.
- Produces: `Theme.Text.keepsOneLine`; `pwText(_:)` keeps its signature.

Design 10.2 says text scales with the system setting; plan 04 builds every font with `Font.custom(_:size:relativeTo:)`, so it does. The build check ran the tour at three sizes (`large`, the default; `extra-extra-extra-large`, the largest standard size; `accessibility-large`, the second accessibility size) and found two breaks, and nothing else:

| Size | Screen | What broke |
| --- | --- | --- |
| extra-extra-extra-large | One show | The 34 pt date column wraps the month: "DE / C", "NO / V". |
| accessibility-large | One show | The day number wraps too: "0 / 2". |
| extra-extra-extra-large | Player | The title is cut to one line ("Remembering Warren B..."): the fixed 248 pt cover leaves no room. |
| accessibility-large | Player | The screen overflows: "Close" sits under the status bar clock. |

What wraps on Home and Shows at the larger sizes (the "Feeds checked" line, tile titles, the agent note) wraps cleanly and stays readable, so it is left alone.

The rule this task applies: **text wraps; two exceptions.** Text inside a fixed-width slot keeps one line and shrinks to fit, down to half its size (`lineLimit(1)`, `minimumScaleFactor(0.5)`); this is the date column, styles `.dayNumber` and `.tinyLabel`. A large picture gives up its room before text does; this is the player cover (at the default size it stays 248 pt). No size is capped, and no other style changes.

- [ ] **Step 1: Run the tour at the two larger sizes and look first**

```bash
SIM=$(xcrun simctl list devices | awk -F'[()]' '/PW06 iPhone 17/ {print $2; exit}')
for size in large extra-extra-extra-large accessibility-large; do
  xcrun simctl ui "$SIM" content_size "$size"
  rm -rf /tmp/pw06/size-$size /tmp/pw06/size-$size.xcresult
  (cd App && TEST_RUNNER_PW_TOUR=1 xcodebuild -project Potterwatch.xcodeproj -scheme Potterwatch \
    -destination "platform=iOS Simulator,id=$SIM" -derivedDataPath build \
    -resultBundlePath /tmp/pw06/size-$size.xcresult CODE_SIGNING_ALLOWED=NO test \
    -only-testing:PotterwatchUITests/ScreenTourTests 2>&1 | grep -E "Test Case.*(passed|failed)")
  xcrun xcresulttool export attachments --path /tmp/pw06/size-$size.xcresult --output-path /tmp/pw06/size-$size > /dev/null
  python3 -I -c '
import json, os, sys
d = sys.argv[1]
for t in json.load(open(os.path.join(d, "manifest.json"))):
    for a in t["attachments"]:
        os.rename(os.path.join(d, a["exportedFileName"]), os.path.join(d, a["suggestedHumanReadableName"].split("_0_")[0] + ".png"))
' /tmp/pw06/size-$size
done
xcrun simctl ui "$SIM" content_size large
```
Expected: three `passed` lines. Compare `1-home.png`, `2-shows.png`, `3-show.png`, `5-player-a.png` and `6-home-playing.png` across the three folders. Expected: the breaks in the table above, and no others. A break the table does not list goes into `deviations-06.md` with a screenshot path, and is fixed by the same rule.

- [ ] **Step 2: Keep the date column on one line**

Old text in `App/Potterwatch/Theme.swift`:

```swift
extension View {
    /// Applies one of the mockup text styles.
    func pwText(_ style: Theme.Text) -> some View {
        font(style.font)
            .tracking(style.tracking)
            .textCase(style.upperCase ? .uppercase : nil)
    }
}
```

New text in `App/Potterwatch/Theme.swift`:

```swift
extension Theme.Text {
    /// Text that sits in a fixed width (the day number and the month in One show's 34 pt date
    /// column) keeps one line and shrinks to fit at large system text sizes instead of breaking
    /// "NOV" into "NO V". Every other style wraps.
    var keepsOneLine: Bool {
        switch self {
        case .dayNumber, .tinyLabel: true
        default: false
        }
    }
}

extension View {
    /// Applies one of the mockup text styles.
    @ViewBuilder
    func pwText(_ style: Theme.Text) -> some View {
        let styled = font(style.font)
            .tracking(style.tracking)
            .textCase(style.upperCase ? .uppercase : nil)
        // Only the one-line styles get a line limit: a limit set here sits closer to the text
        // than a view's own `.lineLimit(2)` and would override it.
        if style.keepsOneLine {
            styled.lineLimit(1).minimumScaleFactor(0.5)
        } else {
            styled
        }
    }
}
```

`.tinyLabel` is also the "Plays next" label; it is short and stays on one line at every size checked.

- [ ] **Step 3: Let the player cover give way**

Old text in `App/Potterwatch/Views/PlayerView.swift`:

```swift
                CoverView(url: item.artworkUrl, size: 248, radius: 10, shadow: .deep)
                    .drift()
                    .frame(maxWidth: .infinity)
```

New text in `App/Potterwatch/Views/PlayerView.swift`:

```swift
                // At large text sizes the cover gives up its room first, so the title, the
                // controls and "Plays next" stay on the screen.
                CoverView(url: item.artworkUrl, size: nil, radius: 10, shadow: .deep)
                    .frame(maxWidth: 248, maxHeight: 248)
                    .drift()
                    .frame(maxWidth: .infinity)
                    .layoutPriority(-1)
```

`CoverView` with `size: nil` fills the space it is given and stays square (plan 04). The scrubber and the controls are untouched, so scrubbing behaves as before.

- [ ] **Step 4: Run the three sizes again and look**

Run Step 1 again. Expected, in `3-show.png`: the day number and the month sit on one line each at all three sizes ("02" over "DEC"). In `5-player-a.png`: at `large` the player looks exactly as before (cover 248 pt; check with `swift /tmp/pw06/diffbox.swift` against the Task 3 `5-player-a.png`: only the time, the bars and the cover's drift position differ); at `extra-extra-extra-large` the cover is smaller (the build check saw about 170 pt) and the title shows on two lines; at `accessibility-large` "Close" sits below the status bar, the title, scrubber, controls and "Plays next" are all on screen, and the cover is a small square. That small cover is the price of keeping the controls on one screen at accessibility sizes.

- [ ] **Step 5: Run the UI tests and commit**

```bash
cd App
xcodebuild -project Potterwatch.xcodeproj -scheme Potterwatch \
  -destination 'platform=iOS Simulator,name=PW06 iPhone 17' -derivedDataPath build \
  CODE_SIGNING_ALLOWED=NO test 2>&1 | grep -E "error:|Test Case.*(passed|failed|skipped)|TEST (SUCCEEDED|FAILED)"
cd ..
git add App/Potterwatch/Theme.swift App/Potterwatch/Views/PlayerView.swift
git commit -m "fix(app): the date column and the player survive large text sizes"
```
Expected: `PressTests` passed, `ResumeTests` passed, `ScreenTourTests` skipped, `** TEST SUCCEEDED **`.

---

### Task 5: The app icon

**Files:**
- Create: `scripts/make-app-icon.swift`
- Create: `App/Potterwatch/Resources/Assets.xcassets/Contents.json`, `App/Potterwatch/Resources/Assets.xcassets/AppIcon.appiconset/Contents.json`, `App/Potterwatch/Resources/Assets.xcassets/AppIcon.appiconset/AppIcon.png`
- Modify: `App/project.yml`

**Interfaces:**
- Consumes: `docs/icon/icon-1024.svg` (design 10.5).
- Produces: the `AppIcon` app icon set; app version 1.0, build 6.

How the PNG is made. The build check tried every tool this Mac has: `rsvg-convert`, `cairosvg`, `inkscape` and ImageMagick are not installed. `sips -s format png` and `qlmanage -t` both render the SVG correctly but write an alpha channel, which App Store icons must not have. AppKit's `NSImage` reads the SVG (the same renderer as `sips`), and drawing it into a Core Graphics context without alpha gives a 3-channel PNG in one step. Its result was compared with a Chromium render of the same SVG (through `agent-browser`): 552 of 1,048,576 pixels differ by more than 8 of 255, all on curve edges, and one pixel by more than 64. So the script below is the tool. It needs only Swift and the system frameworks.

One icon is enough. iOS 26 can show an app's icon in default, dark, clear and tinted looks, and an app may ship a separate picture for each, or an Icon Composer `.icon` file. Potterwatch is light-only, and its icon is already a dark graphite square with an off-white mark, which reads the same on a light and a dark home screen. iOS makes the other looks from the one picture. The build check saw the icon on the simulator's home screen in light and in dark: same picture, rounded corners. The tinted and clear looks are for the owner's eyes (checklist).

- [ ] **Step 1: Write the script**

`scripts/make-app-icon.swift`:

```swift
// Renders docs/icon/icon-1024.svg to a 1024 x 1024 PNG with no alpha channel, for the app icon.
// Usage: swift scripts/make-app-icon.swift <in.svg> <out.png>
import AppKit
import ImageIO
import UniformTypeIdentifiers

let args = CommandLine.arguments
guard args.count == 3 else {
    FileHandle.standardError.write(Data("usage: make-app-icon.swift <in.svg> <out.png>\n".utf8))
    exit(1)
}
let side = 1024
guard let svg = NSImage(contentsOf: URL(fileURLWithPath: args[1])) else {
    FileHandle.standardError.write(Data("cannot read \(args[1])\n".utf8))
    exit(1)
}
// An sRGB context without alpha: the PNG gets three channels, as App Store icons need.
let space = CGColorSpace(name: CGColorSpace.sRGB)!
let context = CGContext(
    data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0, space: space,
    bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
svg.draw(in: NSRect(x: 0, y: 0, width: side, height: side))
NSGraphicsContext.current = nil
let image = context.makeImage()!
let out = URL(fileURLWithPath: args[2])
let destination = CGImageDestinationCreateWithURL(out as CFURL, UTType.png.identifier as CFString, 1, nil)!
CGImageDestinationAddImage(destination, image, nil)
guard CGImageDestinationFinalize(destination) else {
    FileHandle.standardError.write(Data("cannot write \(args[2])\n".utf8))
    exit(1)
}
// Read two pixels back: a corner (graphite) and the middle of the left lens ring (off-white).
let data = context.data!.assumingMemoryBound(to: UInt8.self)
func hex(_ x: Int, _ y: Int) -> String {
    let p = data + y * context.bytesPerRow + x * 4
    return String(format: "#%02X%02X%02X", p[0], p[1], p[2])
}
print("corner \(hex(10, 10)) ring \(hex(240, 524))")
```

- [ ] **Step 2: Make the asset catalog and the PNG**

```bash
mkdir -p App/Potterwatch/Resources/Assets.xcassets/AppIcon.appiconset
cat > App/Potterwatch/Resources/Assets.xcassets/Contents.json <<'EOF'
{
  "info" : {
    "author" : "xcode",
    "version" : 1
  }
}
EOF
cat > App/Potterwatch/Resources/Assets.xcassets/AppIcon.appiconset/Contents.json <<'EOF'
{
  "images" : [
    {
      "filename" : "AppIcon.png",
      "idiom" : "universal",
      "platform" : "ios",
      "size" : "1024x1024"
    }
  ],
  "info" : {
    "author" : "xcode",
    "version" : 1
  }
}
EOF
swift scripts/make-app-icon.swift docs/icon/icon-1024.svg \
  App/Potterwatch/Resources/Assets.xcassets/AppIcon.appiconset/AppIcon.png
sips -g pixelWidth -g pixelHeight -g hasAlpha -g samplesPerPixel \
  App/Potterwatch/Resources/Assets.xcassets/AppIcon.appiconset/AppIcon.png
```
Expected:
```
corner #4B4A45 ring #EDEDE8
.../AppIcon.appiconset/AppIcon.png
  pixelWidth: 1024
  pixelHeight: 1024
  hasAlpha: no
  samplesPerPixel: 3
```
Open the PNG (`open App/Potterwatch/Resources/Assets.xcassets/AppIcon.appiconset/AppIcon.png`): round glasses in off-white on a full graphite square, a play triangle in the right lens, square corners (iOS rounds them).

- [ ] **Step 3: Wire the icon and the version into the project**

Old text in `App/project.yml`:

```yaml
        GENERATE_INFOPLIST_FILE: NO
```

New text in `App/project.yml`:

```yaml
        GENERATE_INFOPLIST_FILE: NO
        ASSETCATALOG_COMPILER_APPICON_NAME: AppIcon
```

Then set the version to 1.0 and the build to 6, whatever plan 05 left there:

```bash
sed -i '' -E 's/CFBundleShortVersionString: "[0-9.]+"/CFBundleShortVersionString: "1.0"/; s/CFBundleVersion: "[0-9]+"/CFBundleVersion: "6"/' App/project.yml
grep -nE "APPICON|CFBundleShortVersionString|CFBundleVersion" App/project.yml
```
Expected: three lines: `ASSETCATALOG_COMPILER_APPICON_NAME: AppIcon`, `CFBundleShortVersionString: "1.0"`, `CFBundleVersion: "6"`. The asset catalog sits under `App/Potterwatch`, which is already the target's source folder, so XcodeGen adds it as a resource by itself.

- [ ] **Step 4: Build and check the built app**

```bash
cd App
xcodegen generate
xcodebuild -project Potterwatch.xcodeproj -scheme Potterwatch \
  -destination 'generic/platform=iOS Simulator' -derivedDataPath build \
  CODE_SIGNING_ALLOWED=NO build 2>&1 | grep -E "error:|warning:|BUILD" | grep -v appintents | sort -u
APP=build/Build/Products/Debug-iphonesimulator/Potterwatch.app
ls "$APP" | grep -E "Assets.car|AppIcon"
plutil -extract CFBundleIcons json -o - "$APP/Info.plist"; echo
plutil -extract CFBundleShortVersionString raw "$APP/Info.plist"
cd ..
```
Expected:
```
** BUILD SUCCEEDED **
AppIcon60x60@2x.png
AppIcon76x76@2x~ipad.png
Assets.car
{"CFBundlePrimaryIcon":{"CFBundleIconFiles":["AppIcon60x60"],"CFBundleIconName":"AppIcon"}}
1.0
```

- [ ] **Step 5: See it on the simulator's home screen, light and dark**

```bash
SIM=$(xcrun simctl list devices | awk -F'[()]' '/PW06 iPhone 17/ {print $2; exit}')
xcrun simctl install "$SIM" App/build/Build/Products/Debug-iphonesimulator/Potterwatch.app
xcrun simctl terminate "$SIM" app.potterwatch.player 2>/dev/null
xcrun simctl io "$SIM" screenshot /tmp/pw06/home-light.png
xcrun simctl ui "$SIM" appearance dark
sleep 2
xcrun simctl io "$SIM" screenshot /tmp/pw06/home-dark.png
xcrun simctl ui "$SIM" appearance light
open /tmp/pw06/home-light.png /tmp/pw06/home-dark.png
```
Expected: the simulator shows its home screen (the app is not in front). In both screenshots the Potterwatch icon shows the glasses on graphite with rounded corners and the name "Potterwatch" under it. If the home screen does not show (another app is in front), press Home in the Simulator (Device menu, Home) and take the screenshots again.

- [ ] **Step 6: Commit**

```bash
git add scripts/make-app-icon.swift App/Potterwatch/Resources/Assets.xcassets App/project.yml
git status --short App   # nothing under App/Generated or App/build, no .xcodeproj
git commit -m "feat(app): the round-glasses app icon; version 1.0"
```

---

### Task 6: The signed build on the phone, and the owner's check

**Files:**
- Create: `docs/superpowers/plans/deviations-06.md` only if something differed from this plan.

**Interfaces:**
- Consumes: the app (Tasks 2 to 5).
- Produces: version 1.0 on the owner's phone; the owner's checklist answers.

- [ ] **Step 1: Run every test once**

```bash
swift test 2>&1 | grep -E "✘|Test run with"
cd App
xcodebuild -project Potterwatch.xcodeproj -scheme Potterwatch \
  -destination 'platform=iOS Simulator,name=PW06 iPhone 17' -derivedDataPath build \
  CODE_SIGNING_ALLOWED=NO test 2>&1 | grep -E "error:|Test Case.*(passed|failed|skipped)|TEST (SUCCEEDED|FAILED)"
cd ..
```
Expected: three package lines with no `✘` (the counts of Task 1 Step 4); `PressTests` and `ResumeTests` passed, `ScreenTourTests` skipped, `** TEST SUCCEEDED **`.

- [ ] **Step 2: Build signed and install on the phone**

The owner connects the phone by cable and unlocks it. These are plan 04 Task 9 Step 4's commands.

```bash
export DEVELOPMENT_TEAM=$(defaults read com.apple.dt.Xcode IDEProvisioningTeamByIdentifier \
  | awk -F' = ' '/teamID/ {gsub(/[;" ]/, "", $2); print $2; exit}')
echo ${#DEVELOPMENT_TEAM}
```
Expected: `10` (the length; never print the id itself).

```bash
cd App
xcodegen generate
xcodebuild -project Potterwatch.xcodeproj -scheme Potterwatch \
  -destination 'generic/platform=iOS' -derivedDataPath build \
  DEVELOPMENT_TEAM="$DEVELOPMENT_TEAM" -allowProvisioningUpdates build 2>&1 | grep -E "error:|BUILD"
xcrun devicectl list devices --json-output /tmp/pw-devices.json > /dev/null
DEVICE=$(python3 -c '
import json
devices = json.load(open("/tmp/pw-devices.json"))["result"]["devices"]
print(next(d["identifier"] for d in devices
           if d["properties"]["hardware"]["deviceType"] == "iPhone"
           and d["properties"]["connection"]["state"] == "connected"))')
xcrun devicectl device install app --device "$DEVICE" build/Build/Products/Debug-iphoneos/Potterwatch.app
xcrun devicectl device process launch --device "$DEVICE" app.potterwatch.player
cd ..
```
Expected: `** BUILD SUCCEEDED **`; both `devicectl` commands end without an error and the app opens on the phone with its shows and progress kept (an install over the same app id keeps its data). The generated project now holds the team id; it is ignored by git (`*.xcodeproj`), so never force-add it. If Python stops with `StopIteration`, the phone is not connected or not unlocked.

- [ ] **Step 3: Check the installed version**

```bash
xcrun devicectl device info apps --device "$DEVICE" --bundle-id app.potterwatch.player 2>/dev/null | grep -E "Potterwatch|1\.0"
```
Expected: a row for `app.potterwatch.player` whose version reads `1.0`. (The flags exist in this Xcode; the table's exact layout was not seen in the build check, which had no phone connected.)

- [ ] **Step 4: The owner's phone checklist**

Give the owner the checklist at the end of this plan. The owner answers each line with OK or with what they saw. Write every "not OK" line into `deviations-06.md` with the line number, fix it, rebuild with Step 2, and ask him to check that line again. Line 26 (the font) is a question for him, not a pass or fail: write his answer into `deviations-06.md` as he gives it.

- [ ] **Step 5: Commit**

```bash
test -f docs/superpowers/plans/deviations-06.md && git add docs/superpowers/plans/deviations-06.md \
  && git commit -m "docs: plan 06 deviations and the owner's phone answers"
```
If there is no deviations file, there is nothing to commit in this step.

---

### Task 7: Close the first version

**Files:**
- Modify: `docs/superpowers/plans/README.md`
- Create: `docs/first-version-done.md`

**Interfaces:**
- Consumes: the owner's answers (Task 6).
- Produces: the plans index up to date; one page that says what the first version is and how to reinstall it.

- [ ] **Step 1: Update the plans index**

In `docs/superpowers/plans/README.md`:

1. Row 06: set the Plan column to `2026-12-03-06-app-motion-icon.md`, the Builds column to `App: motion, haptics, text size, icon, final install`, and the Status column to `built, phone checklist passed`. If lines stay open, write their numbers instead, for example `built, phone checklist: lines 9 and 17 open`.
2. Delete the section "Why 04 to 06 are not written yet" (all are written).
3. Under "Design points the written plans do not cover yet", delete the line that starts with `- The app icon (design 10.5)`. Leave the other lines to the plans that own them.

- [ ] **Step 2: Write `docs/first-version-done.md`**

`docs/first-version-done.md`:

```markdown
# Potterwatch, first version

Version 1.0 (build 6) is on the owner's iPhone. This page says what it does, what it does not do,
and how to build and install it again. The full design is
`docs/superpowers/specs/2026-12-03-potterwatch-design.md`; the build plans are in
`docs/superpowers/plans/`.

## What it does

- Four screens: Home (Continue listening, New), Shows, One show, and the Player, with the mini
  player bar above the tabs.
- Plays streamed and downloaded episodes in the background, with lock-screen and headset
  controls.
- Resumes at the exact second. When an episode ends, the next episode of the same show plays,
  then playback stops. It never crosses to another show.
- Playback speed (0.8 to 2.0), back 15 s, forward 30 s.
- Per show: newest first or oldest first, "unplayed only", "hide short previews".
- Checks feeds when the app opens and in the background, and shows the count of new episodes on
  the icon.
- Downloads new episodes on Wi-Fi and deletes them after they are played.
- Adds a show on the phone by pasting a link; removes one with a long press.
- On the Mac, the `potterwatch` tool and the Claude Code skill keep the list of shows. The list
  travels through iCloud.
- Subtle motion from the approved mockups, a light tap on play and pause, and no motion with
  Reduce Motion on. Text grows with the system text size.

## What it does not do

These were left out on purpose (design section 3). Each can be added later without changing the
design.

- A hand-built play queue, chapters, a sleep timer, show notes with links, video podcasts.
- CarPlay, a Mac app, an iPad layout, an Apple Watch app.
- Dark mode. The app always uses its light look.
- Import from Apple Podcasts.
- A silent push from the Mac that wakes the phone for a daily check at a fixed time.
- A hosted service for agents that cannot run a tool on the Mac.

## Build and install it again

You need this Mac with Xcode signed in to the developer account, and the phone connected by
cable and unlocked. Run from the repository folder (the repository root).

1. Rebuild the Mac tool and the skill:

       scripts/install.sh

2. Read the team id from Xcode into the shell (it is never written into a file):

       export DEVELOPMENT_TEAM=$(defaults read com.apple.dt.Xcode IDEProvisioningTeamByIdentifier \
         | awk -F' = ' '/teamID/ {gsub(/[;" ]/, "", $2); print $2; exit}')

3. Generate the Xcode project and build a signed app:

       cd App
       xcodegen generate
       xcodebuild -project Potterwatch.xcodeproj -scheme Potterwatch \
         -destination 'generic/platform=iOS' -derivedDataPath build \
         DEVELOPMENT_TEAM="$DEVELOPMENT_TEAM" -allowProvisioningUpdates build

4. Install it on the connected phone and open it:

       xcrun devicectl list devices --json-output /tmp/pw-devices.json > /dev/null
       DEVICE=$(python3 -c '
       import json
       devices = json.load(open("/tmp/pw-devices.json"))["result"]["devices"]
       print(next(d["identifier"] for d in devices
                  if d["properties"]["hardware"]["deviceType"] == "iPhone"
                  and d["properties"]["connection"]["state"] == "connected"))')
       xcrun devicectl device install app --device "$DEVICE" build/Build/Products/Debug-iphoneos/Potterwatch.app
       xcrun devicectl device process launch --device "$DEVICE" app.potterwatch.player

Installing over the old app keeps its shows, progress and downloads. A development build stops
opening when its provisioning profile ends; installing it again with these steps renews it.

To make the app icon again after `docs/icon/icon-1024.svg` changes:

    swift scripts/make-app-icon.swift docs/icon/icon-1024.svg \
      App/Potterwatch/Resources/Assets.xcassets/AppIcon.appiconset/AppIcon.png

## Tests

    swift test                       # the shared package, the tool, the app logic
    cd App && xcodegen generate && xcodebuild -project Potterwatch.xcodeproj -scheme Potterwatch \
      -destination 'platform=iOS Simulator,name=iPhone 17' -derivedDataPath build \
      CODE_SIGNING_ALLOWED=NO test   # the app's UI tests
```

- [ ] **Step 3: Commit**

```bash
git add docs/superpowers/plans/README.md docs/first-version-done.md
git commit -m "docs: first version done; plan 06 built and checked on the phone"
```

---

## Phone checklist (for the owner)

You need: the phone with the new Potterwatch, the Mac with the design canvas open, and a show with at least five episodes. Each line is one thing to do, then what you should see. Answer each line with OK, or say what you saw.

**The icon**

1. Go to the home screen. Find Potterwatch. → The icon is round glasses with a play triangle in the right glass, light on dark grey, with round corners like the other icons.
2. Open Settings. Scroll down and tap **Apps**. Find Potterwatch. → The same icon is next to the name.
3. Optional: press and hold the home screen, tap **Edit**, then **Customize**, then **Dark**. → The icon still looks right. Try **Tinted** too. → The glasses are still easy to see. Go back to your usual look.

**Motion** (Reduce Motion must be off: Settings → Accessibility → Motion)

4. Close Potterwatch completely (swipe it away). Open it. → On Home, the big panel and the rows come up a little and fade in, one after another, in about one second.
5. Look at a progress line on Home. → It grows from the left when the screen opens.
6. Tap **Shows**. → The covers come up and fade in, one after another.
7. Open a show. → Its episode rows come up one after another, top first.
8. Tap play on one episode. → Three small bars next to "Playing" move up and down. The same bars move in the dark bar at the bottom.
9. Tap pause. → The bars stop and sit low.
10. Tap play again. Open the big player. Watch the cover for 10 seconds. → It floats up a little and back down, slowly. It is easy to miss; it should feel calm, not busy.
11. Press and hold **−15** without letting go. → The button gets a little smaller. Let go. → It goes back to its size, and the time jumps back 15 seconds.
12. Open a show with many episodes and scroll down fast. → Rows far down appear at once. No empty rows wait to appear.
13. On Home, look at the New list while an episode downloads (right after a feed check on Wi-Fi; pull Home down to check). → Next to "Saving" a small dot fades out and in, slowly.

**The tap you feel**

14. Check Settings → Sounds & Haptics → **System Haptics** is on.
15. Tap play in Potterwatch. → You feel a light tap in your hand.
16. Tap pause. → You feel the same light tap.
17. Lock the phone and tap pause on the lock screen. → No tap. (That is how it should be.)

**Reduce Motion**

18. Open Settings → Accessibility → Motion. Turn on **Reduce Motion**. Then turn on **Prefer Cross-Fade Transitions** (it shows under Reduce Motion).
19. Close Potterwatch completely and open it. → The rows are simply there. Nothing comes up or fades in.
20. Play an episode. → The three bars stand still.
21. Open a show from Shows. → The new screen fades in. It does not slide in from the right.
22. Open the big player. → It fades in. It does not slide up. The cover stands still.
23. Press and hold a button. → It does not get smaller.
24. Go back to Settings and turn **Reduce Motion** off again.

**Bigger text**

25. Open Settings → Display & Brightness → **Text Size**. Move the slider two steps to the right. Open Potterwatch and look at every screen. → All text is bigger. No word is cut in the middle. On One show, the month under each day number is on one line ("NOV", not "NO V"). On the player you can see Close, the title, the controls and "Plays next". Move the slider back.

**The font**

26. Open Home on the phone and the Home screen on the canvas on the Mac, side by side. Compare the letters of "Home", an episode title and "PLAYING NOW". → Tell me if the letters look the same, or how they differ (for example rounder, narrower, heavier). The phone uses the real Hanken Grotesk font; the canvas may have shown a system font instead.
