import SwiftUI
import UIKit

@main
struct PotterwatchApp: App {
    @State private var model = AppModel.make()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(model)
                .task { await model.start() }
                .onChange(of: scenePhase) { _, phase in
                    switch phase {
                    case .active:
                        model.appBecameActive()
                        Task { await model.cameToFront() }
                    case .background:
                        // Ask iOS for a few seconds so the save finishes even when paused.
                        let task = UIApplication.shared.beginBackgroundTask(withName: "save")
                        Task {
                            await model.wentToBackground()
                            UIApplication.shared.endBackgroundTask(task)
                        }
                    default:
                        break
                    }
                }
        }
        .backgroundTask(.appRefresh(BackgroundRefresh.taskId)) { [model] in
            await model.backgroundRefresh()
        }
        .backgroundTask(.urlSession(BackgroundDownloads.sessionId)) { [model] in
            await model.finishBackgroundDownloads()
        }
    }
}
