import UserNotifications

/// The app icon badge (design 7.1): the New episodes that arrived since the owner last had the
/// app open. Zero while he has it open; a background check that finds new episodes raises it
/// (`AppModel.reload()` decides the number). The app asks for badge permission only. It sends
/// no notifications, so there are no sounds and no banners.
@MainActor
final class BadgeUpdater {
    private var asked = false
    private var shown: Int?

    /// Shows the system question once per launch; iOS asks the owner only the first time.
    func askOnce() async {
        guard !asked else { return }
        asked = true
        _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.badge])
    }

    func show(_ count: Int) {
        guard count != shown else { return }
        shown = count
        Task {
            try? await UNUserNotificationCenter.current().setBadgeCount(count)
        }
    }
}
