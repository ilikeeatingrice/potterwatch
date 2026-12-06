import PotterwatchAppCore
import SwiftUI

/// Settings (plan 05), opened from Home: downloads, iCloud, and the last background check.
struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let settings = model.downloadSettings
        ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                HStack(alignment: .firstTextBaseline) {
                    Text("Settings")
                        .pwText(.screenTitle)
                        .foregroundStyle(Theme.graphite)
                        .accessibilityAddTraits(.isHeader)
                    Spacer()
                    Button("Done") { dismiss() }
                        .pwText(.label)
                        .foregroundStyle(Theme.graphite)
                        .frame(minWidth: 44, minHeight: 44)
                        .pressScale()
                        .accessibilityIdentifier("settings.done")
                }

                group("Downloads", index: 0) {
                    Toggle(isOn: Binding(
                        get: { settings.allowCellular },
                        set: { allow in Task { await model.setAllowCellularDownloads(allow) } }
                    )) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Use mobile data").pwText(.episodeTitle)
                            Text("Off: episodes download on Wi-Fi only.")
                                .pwText(.secondary).foregroundStyle(Theme.muted)
                        }
                    }
                    .tint(Theme.graphite)
                    .foregroundStyle(Theme.graphite)
                    .accessibilityIdentifier("settings.mobileData")

                    line("Saved on this phone",
                         Formats.savedLine(count: model.downloadUsage.count, bytes: model.downloadUsage.bytes))
                }

                group("iCloud", index: 1) {
                    line(model.cloudReport.notice == nil ? "Agent changes" : CloudNotice.title,
                         model.cloudReport.settingsLine)
                }

                group("Background check", index: 2) {
                    line("Every 6 hours, when iOS allows",
                         Formats.backgroundCheckLine(model.lastBackgroundCheckAt, now: model.now(), calendar: .app))
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 24)
            .padding(.bottom, 32)
        }
        .background(Theme.ground)
        .task { await model.refreshSettings() }
    }

    private func group<Content: View>(
        _ title: String, index: Int, @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(title).pwText(.label).foregroundStyle(Theme.graphite)
            content()
        }
        .padding(.top, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .top) {
            Rectangle().fill(Theme.graphite).frame(height: 1)
        }
        .riseIn(index: index)
    }

    private func line(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).pwText(.episodeTitle).foregroundStyle(Theme.graphite)
            Text(value)
                .pwText(.secondary)
                .foregroundStyle(Theme.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }
}
