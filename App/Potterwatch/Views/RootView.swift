import SwiftUI

/// Two tabs, the mini player above the tab bar, and the full player on top.
struct RootView: View {
    enum Tab: String { case home = "Home", shows = "Shows" }

    @Environment(AppModel.self) private var model
    @State private var tab: Tab = .home
    @State private var showsPath: [String] = []
    @State private var playerOpen = false
    /// Home's "Show all" fold (design 7.1). Kept here, not in `HomeView`, so it survives a
    /// switch to Shows (which swaps `HomeView` out); not saved, so it starts closed.
    @State private var continueOpen = false

    var body: some View {
        // The bars sit below the screen, not over it: a `.safeAreaInset` here did not reach the
        // scroll views inside the NavigationStack, so the end of Shows and One show stayed
        // under the mini bar and the tab bar. Stacked, every screen ends where the bars begin.
        VStack(spacing: 0) {
            ZStack {
                Theme.ground.ignoresSafeArea()
                switch tab {
                case .home:
                    HomeView(continueOpen: $continueOpen)
                case .shows:
                    NavigationStack(path: $showsPath) {
                        ShowsView()
                            .navigationDestination(for: String.self) { ShowView(showId: $0) }
                    }
                }
            }
            .frame(maxHeight: .infinity)

            VStack(spacing: 0) {
                if model.playback.current != nil {
                    MiniPlayerBar { playerOpen = true }
                }
                MainTabBar(selection: $tab)
            }
            .background(Theme.ground)
        }
        .fullScreenCover(isPresented: $playerOpen) {
            PlayerView()
        }
    }
}

/// The tab bar from the mockups: upper-case words with a dot under the current one.
struct MainTabBar: View {
    @Binding var selection: RootView.Tab

    var body: some View {
        HStack(spacing: 0) {
            ForEach([RootView.Tab.home, .shows], id: \.self) { tab in
                Button {
                    selection = tab
                } label: {
                    VStack(spacing: 4) {
                        Text(tab.rawValue).pwText(.tabLabel)
                        Dot(color: selection == tab ? Theme.graphite : .clear)
                    }
                    .foregroundStyle(selection == tab ? Theme.graphite : Theme.muted)
                    .frame(maxWidth: .infinity, minHeight: 52)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(tab.rawValue)
                .accessibilityIdentifier("tab.\(tab.rawValue.lowercased())")
                .accessibilityAddTraits(selection == tab ? .isSelected : [])
            }
        }
        .padding(.top, 4)
        .overlay(alignment: .top) {
            Rectangle().fill(Theme.hairline).frame(height: 1)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("tabBar")
    }
}
