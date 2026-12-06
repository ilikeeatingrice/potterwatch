import Foundation
import Network
import Observation

/// Whether the phone is on Wi-Fi (design 7.6): a download waits for Wi-Fi when this is false
/// and the mobile-data setting is off, and its row says so. Views never read this directly;
/// they ask `AppModel.downloadStatus(for:)`.
///
/// Wi-Fi means a working connection over Wi-Fi or a cable (`.wiredEthernet`, which is also how
/// a phone on a Mac's shared network is seen). A path over mobile data only, or no path, is not
/// Wi-Fi.
@MainActor
@Observable
final class NetworkWatch {
    private(set) var onWiFi: Bool

    @ObservationIgnored private let monitor: NWPathMonitor?

    /// `fixed` pins the answer and starts no monitor (the UI test world). Without it, debug
    /// builds take the launch argument `-simulateNoWiFi` (like `-simulateFreeSpaceGB`), so the
    /// "Waiting for Wi-Fi" row can be seen without turning Wi-Fi off.
    init(fixed: Bool? = nil) {
        if let pinned = fixed ?? Self.debugNoWiFi() {
            onWiFi = pinned
            monitor = nil
            return
        }
        // Until the first answer, which comes within moments of `start`, assume Wi-Fi: a row
        // should not flash "Waiting for Wi-Fi" at launch.
        onWiFi = true
        let monitor = NWPathMonitor()
        self.monitor = monitor
        monitor.pathUpdateHandler = { [weak self] path in
            let wifi = Self.isWiFi(path)
            Task { @MainActor [weak self] in
                guard let self, self.onWiFi != wifi else { return }
                self.onWiFi = wifi
            }
        }
        monitor.start(queue: DispatchQueue(label: "app.potterwatch.player.network"))
    }

    nonisolated static func isWiFi(_ path: NWPath) -> Bool {
        path.status == .satisfied
            && (path.usesInterfaceType(.wifi) || path.usesInterfaceType(.wiredEthernet))
    }

    /// `-simulateNoWiFi` in debug builds: false (no Wi-Fi). Nil otherwise.
    nonisolated static func debugNoWiFi() -> Bool? {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-simulateNoWiFi") { return false }
        #endif
        return nil
    }
}
