import Foundation
import SwiftUI

@MainActor
final class ConnectionStore: ObservableObject {
    @Published var savedServers: [SavedServer] = []
    @Published var activeClient: DriveAPIClient?
    @Published var activeServer: SavedServer?
    @Published var isConnecting: Bool = false
    @Published var errorMessage: String?
    @Published var pinHighlight: Bool = false

    private let storageKey = "pocketdrive_saved_servers_v1"

    init() {
        loadSavedServers()
    }

    func connect(host: String, portText: String, pin: String) async {
        errorMessage = nil
        pinHighlight = false
        isConnecting = true
        defer { isConnecting = false }

        let port = Int(portText.trimmingCharacters(in: .whitespaces)) ?? 8080
        do {
            let client = try DriveAPIClient(host: host, port: port)
            let info = try await client.fetchInfo()
            if info.authRequired {
                if pin.trimmingCharacters(in: .whitespaces).isEmpty {
                    pinHighlight = true
                    throw DriveAPIError.pinRequired
                }
                try await client.authenticate(pin: pin.trimmingCharacters(in: .whitespaces))
            }
            let saved = SavedServer(
                name: info.name,
                host: host.trimmingCharacters(in: .whitespaces),
                port: port,
                pin: pin.trimmingCharacters(in: .whitespaces),
                lastConnected: Date()
            )
            saveServer(saved)
            self.activeClient = client
            self.activeServer = saved
        } catch DriveAPIError.pinRequired {
            self.pinHighlight = true
            self.errorMessage = DriveAPIError.pinRequired.localizedDescription
        } catch DriveAPIError.invalidPIN {
            self.pinHighlight = true
            self.errorMessage = DriveAPIError.invalidPIN.localizedDescription
        } catch {
            self.errorMessage = error.localizedDescription
        }
    }

    func disconnect() {
        activeClient = nil
        activeServer = nil
    }

    func deleteSaved(_ server: SavedServer) {
        savedServers.removeAll { $0.id == server.id }
        persist()
    }

    private func saveServer(_ server: SavedServer) {
        savedServers.removeAll { $0.id == server.id }
        savedServers.insert(server, at: 0)
        if savedServers.count > 8 {
            savedServers = Array(savedServers.prefix(8))
        }
        persist()
    }

    private func loadSavedServers() {
        guard let data = UserDefaults.standard.data(forKey: storageKey),
              let decoded = try? JSONDecoder().decode([SavedServer].self, from: data) else { return }
        savedServers = decoded
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(savedServers) {
            UserDefaults.standard.set(data, forKey: storageKey)
        }
    }
}
