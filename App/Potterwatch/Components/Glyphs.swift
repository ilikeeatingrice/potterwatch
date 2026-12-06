import SwiftUI

// The mockups' small SVG icons, drawn on a 24 × 24 grid and scaled to the frame.

/// `M8 5v14l11-7z`
struct PlayGlyph: Shape {
    func path(in rect: CGRect) -> Path {
        let s = rect.width / 24
        var path = Path()
        path.move(to: CGPoint(x: 8 * s, y: 5 * s))
        path.addLine(to: CGPoint(x: 8 * s, y: 19 * s))
        path.addLine(to: CGPoint(x: 19 * s, y: 12 * s))
        path.closeSubpath()
        return path
    }
}

/// `M7 5h4v14H7zM13 5h4v14h-4z`
struct PauseGlyph: Shape {
    func path(in rect: CGRect) -> Path {
        let s = rect.width / 24
        var path = Path()
        path.addRect(CGRect(x: 7 * s, y: 5 * s, width: 4 * s, height: 14 * s))
        path.addRect(CGRect(x: 13 * s, y: 5 * s, width: 4 * s, height: 14 * s))
        return path
    }
}

/// `M15 5l-7 7 7 7` (back), `M5 9l7 7 7-7` (close, down) and `M5 15l7-7 7 7` (up), drawn as
/// strokes. Up is the fold line's "Show fewer" (task 10).
struct ChevronGlyph: Shape {
    enum Direction { case back, down, up }
    var direction: Direction

    func path(in rect: CGRect) -> Path {
        let s = rect.width / 24
        var path = Path()
        switch direction {
        case .back:
            path.move(to: CGPoint(x: 15 * s, y: 5 * s))
            path.addLine(to: CGPoint(x: 8 * s, y: 12 * s))
            path.addLine(to: CGPoint(x: 15 * s, y: 19 * s))
        case .down:
            path.move(to: CGPoint(x: 5 * s, y: 9 * s))
            path.addLine(to: CGPoint(x: 12 * s, y: 16 * s))
            path.addLine(to: CGPoint(x: 19 * s, y: 9 * s))
        case .up:
            path.move(to: CGPoint(x: 5 * s, y: 15 * s))
            path.addLine(to: CGPoint(x: 12 * s, y: 8 * s))
            path.addLine(to: CGPoint(x: 19 * s, y: 15 * s))
        }
        return path
    }
}

/// `M12 5v14M5 12h14`
struct PlusGlyph: Shape {
    func path(in rect: CGRect) -> Path {
        let s = rect.width / 24
        var path = Path()
        path.move(to: CGPoint(x: 12 * s, y: 5 * s))
        path.addLine(to: CGPoint(x: 12 * s, y: 19 * s))
        path.move(to: CGPoint(x: 5 * s, y: 12 * s))
        path.addLine(to: CGPoint(x: 19 * s, y: 12 * s))
        return path
    }
}

/// A 6 pt round dot: "Plays next", "new", the active tab, "Saved".
struct Dot: View {
    var color: Color = Theme.graphite

    var body: some View {
        Circle().fill(color).frame(width: 6, height: 6)
    }
}

/// `M5 12l5 5 9-10`: the check mark on a selected filter chip.
struct CheckGlyph: Shape {
    func path(in rect: CGRect) -> Path {
        let s = rect.width / 24
        var path = Path()
        path.move(to: CGPoint(x: 5 * s, y: 12 * s))
        path.addLine(to: CGPoint(x: 10 * s, y: 17 * s))
        path.addLine(to: CGPoint(x: 19 * s, y: 7 * s))
        return path
    }
}

/// Three slider lines with knobs: the Settings button on Home. The mockups have no settings
/// icon; this one uses the same 24-unit grid and stroke as the other glyphs.
struct SlidersGlyph: Shape {
    func path(in rect: CGRect) -> Path {
        let s = rect.width / 24
        var path = Path()
        for (y, knob) in [(6.0, 15.0), (12.0, 8.0), (18.0, 13.0)] {
            path.move(to: CGPoint(x: 4 * s, y: y * s))
            path.addLine(to: CGPoint(x: 20 * s, y: y * s))
            path.addEllipse(in: CGRect(x: (knob - 2) * s, y: (y - 2) * s, width: 4 * s, height: 4 * s))
        }
        return path
    }
}

/// `circle cx=12 cy=12 r=8` and `M12 7.5V12l3 2`: a clock face, the History button on Home
/// (task 10, mockup `History.dc.html`). Lines only, like the sliders glyph beside it.
struct ClockGlyph: Shape {
    func path(in rect: CGRect) -> Path {
        let s = rect.width / 24
        var path = Path()
        path.addEllipse(in: CGRect(x: 4 * s, y: 4 * s, width: 16 * s, height: 16 * s))
        path.move(to: CGPoint(x: 12 * s, y: 7.5 * s))
        path.addLine(to: CGPoint(x: 12 * s, y: 12 * s))
        path.addLine(to: CGPoint(x: 15 * s, y: 14 * s))
        return path
    }
}

// Task 09: the download button's three looks (design 7.6). Line glyphs on the same 24-unit
// grid, stroked in graphite like the others; none comes from the mockups, which have no
// download button.

/// `M12 4v11M7 10.5l5 5 5-5M5 19.5h14`: an arrow down into a short tray. "Save to phone".
struct DownloadGlyph: Shape {
    func path(in rect: CGRect) -> Path {
        let s = rect.width / 24
        var path = Path()
        path.move(to: CGPoint(x: 12 * s, y: 4 * s))
        path.addLine(to: CGPoint(x: 12 * s, y: 15 * s))
        path.move(to: CGPoint(x: 7 * s, y: 10.5 * s))
        path.addLine(to: CGPoint(x: 12 * s, y: 15.5 * s))
        path.addLine(to: CGPoint(x: 17 * s, y: 10.5 * s))
        path.move(to: CGPoint(x: 5 * s, y: 19.5 * s))
        path.addLine(to: CGPoint(x: 19 * s, y: 19.5 * s))
        return path
    }
}

/// A thin ring, `circle cx=12 cy=12 r=9`: the outline of "Stop saving".
struct RingGlyph: Shape {
    func path(in rect: CGRect) -> Path {
        let s = rect.width / 24
        return Path(ellipseIn: CGRect(x: 3 * s, y: 3 * s, width: 18 * s, height: 18 * s))
    }
}

/// `rect x=9 y=9 width=6 height=6 rx=1.2`, filled: the stop square inside the ring.
struct StopGlyph: Shape {
    func path(in rect: CGRect) -> Path {
        let s = rect.width / 24
        return Path(
            roundedRect: CGRect(x: 9 * s, y: 9 * s, width: 6 * s, height: 6 * s),
            cornerRadius: 1.2 * s, style: .continuous)
    }
}
