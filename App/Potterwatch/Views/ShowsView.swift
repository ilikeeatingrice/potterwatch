import PotterwatchAppCore
import SwiftUI

/// Shows (design 7.2, mockup `Shows.dc.html`): a grid of covers, three per row, newest added
/// first, then the "Add a show" tile and the note about the agent.
struct ShowsView: View {
    @Environment(AppModel.self) private var model
    @State private var addOpen = false
    @State private var removing: ShowSummary?

    private let columns = Array(
        repeating: GridItem(.flexible(), spacing: 14, alignment: .top), count: 3)

    var body: some View {
        let now = model.now()
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Text("Shows")
                        .pwText(.screenTitle)
                        .foregroundStyle(Theme.graphite)
                        .accessibilityAddTraits(.isHeader)
                    Spacer()
                    Text(Formats.showsLine(
                        shows: model.shows.count, new: model.shows.reduce(0) { $0 + $1.newCount }))
                        .pwText(.small)
                        .foregroundStyle(Theme.muted)
                }
                .padding(.horizontal, 4)

                LazyVGrid(columns: columns, spacing: 20) {
                    ForEach(Array(model.shows.enumerated()), id: \.element.id) { index, summary in
                        NavigationLink(value: summary.id) {
                            ShowTile(summary: summary, now: now)
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("show-\(summary.id)")
                        .riseIn(index: index)
                        .contextMenu {
                            Button("Remove show", role: .destructive) { removing = summary }
                        }
                    }
                    AddShowTile { addOpen = true }
                        .riseIn(index: model.shows.count)
                }
                .padding(.horizontal, 4)

                // The note about the agent; "Agent changes are not arriving" while iCloud is
                // signed out, off for the app, or full.
                VStack(alignment: .leading, spacing: 6) {
                    Text(model.cloudReport.notice == nil ? "Your agent keeps this list" : CloudNotice.title)
                        .pwText(.label)
                        .foregroundStyle(Theme.graphite)
                    Text(model.cloudReport.notice?.reason
                         ?? "Ask your agent to add or remove a show. The change arrives here in about a minute. The app shows no recommendations.")
                        .pwText(.note)
                        .foregroundStyle(Theme.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("shows.note")
                .padding(.horizontal, 4)
                .padding(.top, 14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .overlay(alignment: .top) {
                    Rectangle().fill(Theme.graphite).frame(height: 1)
                }
                .padding(.horizontal, 4)
            }
            .padding(.horizontal, 16)
            .padding(.top, 24)
            .padding(.bottom, 24)
        }
        .background(Theme.ground)
        .refreshable { await model.pullToRefresh() }
        .toolbar(.hidden, for: .navigationBar)
        .sheet(isPresented: $addOpen) {
            AddShowSheet()
        }
        .confirmationDialog(
            "Remove \(removing?.show.title ?? "this show")?",
            isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
            titleVisibility: .visible,
            presenting: removing
        ) { summary in
            Button("Remove show", role: .destructive) {
                Task { await model.removeShow(summary.id) }
            }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("Its downloads are deleted now. Your listening progress stays, so adding it again brings it back.")
        }
    }
}

private struct ShowTile: View {
    var summary: ShowSummary
    var now: Date

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            CoverView(url: summary.show.artworkUrl, radius: 8, shadow: .soft)
            VStack(alignment: .leading, spacing: 2) {
                Text(summary.show.title)
                    .pwText(.tileTitle)
                    .foregroundStyle(Theme.graphite)
                    .lineLimit(2)
                if summary.newCount > 0 {
                    HStack(spacing: 6) {
                        Dot()
                        Text("\(summary.newCount) new")
                    }
                    .font(Theme.font(12, .semibold, relativeTo: .caption))
                    .foregroundStyle(Theme.graphite)
                } else if let last = summary.lastEpisodeAt {
                    Text(Formats.shortDate(last, now: now, calendar: .app))
                        .pwText(.small)
                        .foregroundStyle(Theme.muted)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
    }
}

/// The dashed "Add a show" tile. It opens `AddShowSheet`.
private struct AddShowTile: View {
    var action: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button(action: action) {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(Theme.muted, style: StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
                    .aspectRatio(1, contentMode: .fit)
                    .overlay {
                        PlusGlyph()
                            .stroke(Theme.graphite, style: StrokeStyle(lineWidth: 1.6, lineCap: .round))
                            .frame(width: 26, height: 26)
                    }
            }
            .buttonStyle(.plain)
            .pressScale()
            .accessibilityLabel("Add a show by pasting a link")
            .accessibilityIdentifier("shows.add")
            VStack(alignment: .leading, spacing: 2) {
                Text("Add a show")
                    .pwText(.tileTitle)
                    .foregroundStyle(Theme.graphite)
                Text("Paste a link")
                    .pwText(.small)
                    .foregroundStyle(Theme.muted)
            }
        }
    }
}
