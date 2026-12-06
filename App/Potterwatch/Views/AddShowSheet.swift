import PotterwatchAppCore
import SwiftUI

/// "Add a show" (design 7.2): paste a feed address or an Apple Podcasts link.
struct AddShowSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var adding = false
    @State private var message: String?
    @State private var finished = false
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .firstTextBaseline) {
                Text("Add a show")
                    .pwText(.showTitle)
                    .foregroundStyle(Theme.graphite)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Button(finished ? "Done" : "Cancel") { dismiss() }
                    .pwText(.label)
                    .foregroundStyle(Theme.graphite)
                    .frame(minWidth: 44, minHeight: 44)
                    .pressScale()
                    .accessibilityIdentifier("addShow.close")
            }

            Text("Paste the show's feed address, or its link from Apple Podcasts.")
                .pwText(.note)
                .foregroundStyle(Theme.muted)
                .fixedSize(horizontal: false, vertical: true)

            TextField("https://", text: $text, axis: .vertical)
                .pwText(.note)
                .foregroundStyle(Theme.graphite)
                .tint(Theme.graphite)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .keyboardType(.URL)
                .focused($focused)
                .lineLimit(1...4)
                .padding(14)
                .background(Theme.panel, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .disabled(adding || finished)
                .accessibilityIdentifier("addShow.field")

            HStack(spacing: 12) {
                PasteButton(payloadType: String.self) { strings in
                    guard let first = strings.first else { return }
                    Task { @MainActor in
                        text = first
                        await add()
                    }
                }
                .buttonBorderShape(.capsule)
                .tint(Theme.graphite)
                .disabled(adding || finished)

                Button {
                    Task { await add() }
                } label: {
                    Text(adding ? "Checking the feed…" : "Add")
                        .font(Theme.font(14, .semibold, relativeTo: .subheadline))
                        .foregroundStyle(Theme.white)
                        .padding(.horizontal, 20)
                        .frame(minHeight: 44)
                        .background(Theme.graphite, in: Capsule())
                }
                .buttonStyle(.plain)
                .pressScale()
                .disabled(adding || finished || text.trimmingCharacters(in: .whitespaces).isEmpty)
                .accessibilityIdentifier("addShow.add")
            }

            if let message {
                Text(message)
                    .pwText(.note)
                    .foregroundStyle(Theme.graphite)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("addShow.message")
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 20)
        .padding(.top, 20)
        .background(Theme.ground)
        .presentationDetents([.medium, .large])
        .onAppear { focused = true }
    }

    private func add() async {
        guard !adding else { return }
        adding = true
        message = nil
        defer { adding = false }
        do {
            switch try await model.addShow(text) {
            case .added(_, _, waitingForICloud: false):
                dismiss()
            case .added(_, let title, waitingForICloud: true):
                message = "\(title) is on this phone. iCloud is not available, so your agent sees it when iCloud is back."
                finished = true
            case .alreadyOnList(_, let title):
                message = "\(title) is already on your list."
                finished = true
            }
        } catch let error as AddShowError {
            message = error.message
        } catch {
            message = error.localizedDescription
        }
    }
}
