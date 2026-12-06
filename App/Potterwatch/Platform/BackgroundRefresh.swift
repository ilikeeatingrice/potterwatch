import BackgroundTasks
import Foundation

/// The background feed check (design 6.1): an iOS app refresh task, asked for every 6 hours.
/// iOS decides when it really runs. `PotterwatchApp` handles it with SwiftUI's
/// `.backgroundTask(.appRefresh(...))`, which wraps the `BGAppRefreshTask` and cancels the
/// Swift task when iOS's time runs out.
enum BackgroundRefresh {
    nonisolated static let taskId = "app.potterwatch.player.refresh"
    nonisolated static let interval: TimeInterval = 6 * 60 * 60

    /// Asks for the next run about 6 hours after `now`. A new request replaces the old one. The
    /// simulator does not run app refresh tasks; there `submit` fails and nothing happens.
    static func schedule(after now: Date = Date()) {
        let request = BGAppRefreshTaskRequest(identifier: taskId)
        request.earliestBeginDate = now.addingTimeInterval(interval)
        try? BGTaskScheduler.shared.submit(request)
    }
}
