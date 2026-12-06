import SwiftUI
import UIKit

/// A podcast cover: the only colour in the app. Rounded corners and a soft shadow.
/// With `size` nil the cover fills the width it is given and stays square.
struct CoverView: View {
    enum Shadow {
        case none
        /// 0 6 14 at 16 to 18 %: list covers and tiles.
        case soft
        /// 0 22 36 at 22 %: the player.
        case deep
    }

    var url: String?
    var size: CGFloat?
    var radius: CGFloat
    var shadow: Shadow = .none

    @State private var image: UIImage?
    @State private var imageURL: String?

    private var displayedImage: UIImage? {
        guard let url else { return nil }
        return (imageURL == url ? image : nil) ?? ArtworkStore.shared.cachedImage(for: url)
    }

    private var testingCovers: Bool {
        ProcessInfo.processInfo.arguments.contains("-uiTestCovers")
    }

    var body: some View {
        Color.clear
            .aspectRatio(1, contentMode: .fit)
            .frame(width: size, height: size)
            .background {
                if let image = displayedImage {
                    Image(uiImage: image).resizable().scaledToFill()
                } else {
                    Theme.hairline
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
            .shadow(color: shadowColor, radius: shadowRadius, y: shadowY)
            .accessibilityElement(children: .ignore)
            .accessibilityIdentifier(testingCovers ? "cover" : "")
            .accessibilityLabel(testingCovers ? "cover" : "")
            .accessibilityValue(testingCovers ? (displayedImage == nil ? "empty" : "drawn") : "")
            .accessibilityHidden(!testingCovers)
            .task(id: url) {
                guard let url else { image = nil; imageURL = nil; return }
                let store = ArtworkStore.shared
                let loaded: UIImage?
                if let cached = store.cachedImage(for: url) {
                    loaded = cached
                } else {
                    loaded = await store.image(for: url)
                }
                guard !Task.isCancelled else { return }
                image = loaded
                imageURL = url
            }
    }

    private var shadowColor: Color {
        switch shadow {
        case .none: .clear
        case .soft: Theme.shadowInk.opacity(0.17)
        case .deep: Theme.shadowInk.opacity(0.22)
        }
    }

    private var shadowRadius: CGFloat { shadow == .deep ? 18 : 7 }
    private var shadowY: CGFloat { shadow == .deep ? 22 : 6 }
}
