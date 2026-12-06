import PotterwatchAppCore
import SwiftUI

/// The download button on every episode row: Home, One show and the player (design 7.6,
/// changed 2026-12-04: downloads on demand). Three looks, each a graphite line glyph in a
/// 44 pt target:
///
/// - not saved (`.notSaved`, `.noSpace`): an arrow down into a tray. Tap saves (for `.noSpace`
///   it tries again).
/// - saving (`.saving`, `.waitingForWiFi`): a thin ring with a stop square, and the blinking
///   `SavingDot` just left of it. Tap stops and deletes what came so far.
/// - saved (`.saved`): a check. Tap opens a menu with "Remove download", the same words as the
///   long-press menu on One show.
///
/// The row decides whether there is a button at all (`AppModel.downloadStatus(for:)` is nil
/// when there is nothing to fetch or the model cannot download). Like the other non-play
/// buttons it shrinks while pressed and gives no haptic tap.
struct DownloadButton: View {
    var status: DownloadStatus
    /// What UI tests find it by: `download-<guid>` on rows, `player.download` in the player.
    var identifier: String
    var onSave: () -> Void
    /// Stops a running download, or removes the saved file.
    var onRemove: () -> Void

    /// The glyph's side. The play glyph on a 44 pt play button is 16 pt; a line glyph needs a
    /// little more to weigh the same.
    static let glyphSize: CGFloat = 20
    /// The touch target (design 10.3).
    static let target: CGFloat = 44

    var body: some View {
        Group {
            switch status {
            case .notSaved, .noSpace:
                Button(action: onSave) {
                    face { DownloadGlyph().stroke(Theme.graphite, style: Self.line) }
                }
                .accessibilityLabel("Save to phone")
            case .saving, .waitingForWiFi:
                Button(action: onRemove) {
                    face { SavingFace() }
                }
                .accessibilityLabel("Stop saving")
            case .saved:
                Menu {
                    Button("Remove download", action: onRemove)
                } label: {
                    face { CheckGlyph().stroke(Theme.graphite, style: Self.line) }
                }
                .menuStyle(.button)
                .accessibilityLabel("Saved on phone")
                .accessibilityHint("Opens Remove download")
            }
        }
        .buttonStyle(.plain)
        .pressScale()
        .accessibilityIdentifier(identifier)
        .accessibilityValue(Self.value(status))
    }

    /// 1.7 pt round strokes, a hair heavier than the 1.5 pt play-button ring so the small
    /// glyphs read as firmly as the filled play triangle beside them.
    static let line = StrokeStyle(lineWidth: 1.7, lineCap: .round, lineJoin: .round)

    /// What VoiceOver and the UI tests read as the button's state.
    static func value(_ status: DownloadStatus) -> String {
        switch status {
        case .notSaved: "not saved"
        case .saving: "saving"
        case .waitingForWiFi: "waiting for Wi-Fi"
        case .noSpace: "no room"
        case .saved: "saved"
        }
    }

    private func face(@ViewBuilder _ glyph: () -> some View) -> some View {
        glyph()
            .frame(width: Self.glyphSize, height: Self.glyphSize)
            .frame(width: Self.target, height: Self.target)
            .contentShape(Rectangle())
    }
}

/// The saving look: a thin ring with a small filled stop square in it, and the slow blinking
/// dot just left of the ring, where the old "• Saving" mark had it (Reduce Motion: the dot
/// stays full, inside `SavingDot`). The ring stays centred in the target like the other looks.
private struct SavingFace: View {
    var body: some View {
        ZStack {
            RingGlyph().stroke(Theme.graphite, lineWidth: 1.5)
            StopGlyph().fill(Theme.graphite)
        }
        .frame(width: DownloadButton.glyphSize, height: DownloadButton.glyphSize)
        .overlay(alignment: .leading) {
            // 6 pt dot, about 4 pt clear of the ring.
            SavingDot().offset(x: -8)
        }
    }
}
