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
