import Foundation
import Network
import SwiftUI

@MainActor
final class NetworkStatus: ObservableObject {
    static let shared = NetworkStatus()
    @Published private(set) var isOnline = true
    let snapshot = ConnectivitySnapshot()
    private init() {
        snapshot.start { [weak self] online in self?.isOnline = online }
    }
}

/// The cache reads this snapshot synchronously from background tasks.
/// Its mutable value is guarded by lock; UI publication belongs to NetworkStatus.
final class ConnectivitySnapshot: @unchecked Sendable {
    private let monitor = NWPathMonitor()
    private let queue = DispatchQueue(label: "pinktax.connectivity")
    private let lock = NSLock()
    private var online = true
    var isOnline: Bool { lock.withLock { online } }
    func start(onChange: @escaping @MainActor @Sendable (Bool) -> Void) {
        monitor.pathUpdateHandler = { [weak self] path in
            let available = path.status == .satisfied
            self?.lock.withLock { self?.online = available }
            Task { @MainActor in onChange(available) }
        }
        monitor.start(queue: queue)
    }
    deinit { monitor.cancel() }
}
