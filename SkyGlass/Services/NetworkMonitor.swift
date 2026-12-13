import Network
import Observation

@Observable
final class NetworkMonitor {
    var isOnline = true
    var isExpensive = false
    private let monitor = NWPathMonitor()

    init() {
        monitor.pathUpdateHandler = { [weak self] path in
            DispatchQueue.main.async {
                self?.isOnline = path.status == .satisfied
                self?.isExpensive = path.isExpensive || path.isConstrained
            }
        }
        monitor.start(queue: DispatchQueue(label: "app.skyglass.network"))
    }

    deinit { monitor.cancel() }
}
