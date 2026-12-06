import PotterwatchAppCore
import SwiftUI

/// The long-press menu of an episode row: "Save to phone" or "Remove download", then "Mark as
/// played" or "Mark as unplayed". One show and History use it (`.contextMenu { EpisodeMenu(...) }`).
struct EpisodeMenu: View {
    @Environment(AppModel.self) private var model
    var episode: EpisodeRecord

    var body: some View {
        if model.canDownload {
            if episode.hasDownload {
                Button("Remove download") { Task { await model.removeDownload(episode.key) } }
            } else if !episode.isFinished {
                Button("Save to phone") { Task { await model.saveToPhone(episode.key) } }
            }
        }
        if episode.isFinished {
            Button("Mark as unplayed") { Task { await model.markUnplayed(episode.key) } }
        } else {
            Button("Mark as played") { Task { await model.markPlayed(episode.key) } }
        }
    }
}
