import SwiftUI

@main
struct PocketDriveApp: App {
    @StateObject private var connectionStore = ConnectionStore()

    var body: some Scene {
        WindowGroup {
            Group {
                if let client = connectionStore.activeClient,
                   let activeServer = connectionStore.activeServer {
                    DriveHomeView(client: client, server: activeServer) {
                        connectionStore.disconnect()
                    }
                } else {
                    ConnectView()
                }
            }
            .environmentObject(connectionStore)
        }
    }
}
