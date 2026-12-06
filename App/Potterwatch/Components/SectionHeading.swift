import SwiftUI

/// A section title on a graphite rule, like a track listing: "NEW ........ 3 episodes".
/// With an `action` the count is followed by a small text button ("Clear all", mockup
/// `NewClear.dc.html`); without one the heading is what it always was.
struct SectionHeading: View {
    /// The text button at the right end of the heading.
    struct Action {
        var title: String
        var label: String
        var identifier: String
        var perform: () -> Void
    }

    var title: String
    var trailing: String?
    var action: Action?

    /// The button's touch target reaches this far above and below its text, into the space the
    /// heading already has (Home puts 18 pt above it; 6 pt and the rule are below), so the
    /// heading's height and rule do not move. The text is about 16 pt tall, so 21.5 + 16 + 7
    /// makes the 44 pt target; the 3.5 pt above Home's 18 lie in the row above, where a touch
    /// may not reach.
    private static let reachAbove: CGFloat = 21.5
    private static let reachBelow: CGFloat = 7

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 0) {
            Text(title)
                .pwText(.label)
                .foregroundStyle(Theme.graphite)
                .fixedSize()
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 8)
            if let trailing {
                // At large text sizes the count shrinks before the title or the button is cut.
                Text(trailing)
                    .pwText(.small)
                    .foregroundStyle(Theme.muted)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
            }
            if let action {
                button(action)
                    .padding(.leading, trailing == nil ? 0 : 14)
            }
        }
        .padding(.bottom, 6)
        .overlay(alignment: .bottom) {
            Rectangle().fill(Theme.graphite).frame(height: 1)
        }
    }

    private func button(_ action: Action) -> some View {
        Button(action: action.perform) {
            Text(action.title)
                .font(Theme.font(12, .bold, relativeTo: .caption))
                .foregroundStyle(Theme.graphite)
                .lineLimit(1)
                .fixedSize()
                .padding(.top, Self.reachAbove)
                .padding(.bottom, Self.reachBelow)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .pressScale()
        // Takes the reach back out of the layout: the button is only as tall as its text.
        .padding(.top, -Self.reachAbove)
        .padding(.bottom, -Self.reachBelow)
        .accessibilityLabel(action.label)
        .accessibilityIdentifier(action.identifier)
    }
}
