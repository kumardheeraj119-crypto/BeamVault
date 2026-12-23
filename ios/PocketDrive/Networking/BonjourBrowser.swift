import Foundation
import Network

struct DiscoveredServer: Identifiable, Equatable {
    let id: String
    let name: String
    let host: String
    let port: Int
}

/// Discovers BeamVault Android servers on the same Wi-Fi using Bonjour (_beamvault._tcp.)
@MainActor
final class BonjourBrowser: ObservableObject {
    @Published var servers: [DiscoveredServer] = []
    private var browser: NWBrowser?

    func start() {
        stop()
        let params = NWParameters()
        let b = NWBrowser(for: .bonjour(type: "_beamvault._tcp.", domain: nil), using: params)
        b.browseResultsChangedHandler = { [weak self] results, _ in
            guard let self else { return }
            let activeNames = Set(results.compactMap { result -> String? in
                if case let .service(name, _, _, _) = result.endpoint { return name }
                return nil
            })
            Task { @MainActor in
                self.servers.removeAll { !activeNames.contains($0.name) }
                for r in results {
                    if case let .service(name, _, _, _) = r.endpoint {
                        let conn = NWConnection(to: r.endpoint, using: .tcp)
                        conn.stateUpdateHandler = { state in
                            switch state {
                            case .ready:
                                if let path = conn.currentPath,
                                   let remote = path.remoteEndpoint,
                                   case let .hostPort(host, port) = remote {
                                    let hostStr = "\(host)".components(separatedBy: "%").first ?? "\(host)"
                                    let entry = DiscoveredServer(id: "\(hostStr):\(port.rawValue)", name: name, host: hostStr, port: Int(port.rawValue))
                                    Task { @MainActor in
                                        if !self.servers.contains(where: { $0.id == entry.id }) {
                                            self.servers.append(entry)
                                        }
                                    }
                                }
                                conn.cancel()
                            case .failed, .cancelled:
                                conn.cancel()
                            default:
                                break
                            }
                        }
                        conn.start(queue: .global())
                    }
                }
            }
        }
        b.start(queue: .global())
        browser = b
    }

    func stop() {
        browser?.cancel()
        browser = nil
    }
}
