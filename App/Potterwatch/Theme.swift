import SwiftUI

/// Colours, type and shadows from design section 10. There is no accent colour and no black.
enum Theme {
    static let ground = Color(hex: 0xEDEDE8)
    static let panel = Color(hex: 0xF8F8F5)
    static let graphite = Color(hex: 0x4B4A45)
    static let muted = Color(hex: 0x686861)
    static let hairline = Color(hex: 0xD4D4CC)
    static let track = Color(hex: 0xDCDCD5)
    static let onDarkMuted = Color(hex: 0xC4C4BC)
    static let white = Color(hex: 0xFFFFFF)
    /// Only for soft shadows under covers and buttons, as in the mockups (rgba(26,26,24,a)).
    static let shadowInk = Color(hex: 0x1A1A18)

    enum Weight: String {
        case regular = "HankenGrotesk-Regular"
        case medium = "HankenGrotesk-Medium"
        case semibold = "HankenGrotesk-SemiBold"
        case bold = "HankenGrotesk-Bold"
    }

    /// Hanken Grotesk at `size`, scaled with the system text size like `relativeTo`.
    static func font(_ size: CGFloat, _ weight: Weight, relativeTo style: Font.TextStyle = .body) -> Font {
        .custom(weight.rawValue, size: size, relativeTo: style)
    }

    /// Every text style in the mockups. `tracking` is in points (CSS em × size).
    enum Text {
        case screenTitle, showTitle, playerTitle, panelTitle
        case episodeTitle, miniTitle, tileTitle, switchLabel
        case note, secondary, small, label, tabLabel, tinyLabel, dayNumber, controlNumber

        var font: Font {
            switch self {
            case .screenTitle: Theme.font(34, .semibold, relativeTo: .largeTitle)
            case .showTitle: Theme.font(28, .semibold, relativeTo: .title)
            case .playerTitle: Theme.font(26, .semibold, relativeTo: .title)
            case .panelTitle: Theme.font(19, .semibold, relativeTo: .title3)
            case .episodeTitle: Theme.font(15, .semibold, relativeTo: .body)
            case .miniTitle, .tileTitle, .switchLabel: Theme.font(14, .semibold, relativeTo: .subheadline)
            case .note: Theme.font(14, .regular, relativeTo: .subheadline)
            case .secondary: Theme.font(13, .regular, relativeTo: .footnote)
            case .small: Theme.font(12, .regular, relativeTo: .caption).monospacedDigit()
            case .label, .tabLabel: Theme.font(11, .bold, relativeTo: .caption2)
            case .tinyLabel: Theme.font(10, .bold, relativeTo: .caption2)
            case .dayNumber: Theme.font(22, .medium, relativeTo: .title2).monospacedDigit()
            case .controlNumber: Theme.font(14, .bold, relativeTo: .subheadline).monospacedDigit()
            }
        }

        var tracking: CGFloat {
            switch self {
            case .screenTitle: -0.68
            case .showTitle: -0.56
            case .playerTitle: -0.52
            case .panelTitle: -0.19
            case .dayNumber: -0.44
            case .label: 1.54
            case .tabLabel: 1.32
            case .tinyLabel: 1.4
            default: 0
            }
        }

        var upperCase: Bool {
            switch self {
            case .label, .tabLabel, .tinyLabel: true
            default: false
            }
        }
    }
}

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

extension Color {
    init(hex: UInt32) {
        self.init(
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255)
    }
}

extension Calendar {
    /// The calendar every `Formats` call in the app uses.
    static var app: Calendar { .current }
}
