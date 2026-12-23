import Foundation

/// Persists pinned Drive files locally on iPhone inside Documents/OfflineFiles
/// so they remain accessible even without Wi-Fi or when away from the server.
final class OfflineStore {
    static let shared = OfflineStore()

    private let folderURL: URL

    private init() {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        self.folderURL = docs.appendingPathComponent("OfflineFiles", isDirectory: true)
        try? FileManager.default.createDirectory(at: folderURL, withIntermediateDirectories: true)
    }

    func localURL(for item: DriveItem) -> URL {
        let safe = item.path.replacingOccurrences(of: "/", with: "__")
        return folderURL.appendingPathComponent(safe)
    }

    func isSavedOffline(_ item: DriveItem) -> Bool {
        FileManager.default.fileExists(atPath: localURL(for: item).path)
    }

    func saveOffline(item: DriveItem, client: DriveAPIClient) async throws -> URL {
        let temp = try await client.downloadToTempFile(item: item)
        let dest = localURL(for: item)
        try? FileManager.default.removeItem(at: dest)
        try FileManager.default.copyItem(at: temp, to: dest)
        return dest
    }

    func removeOffline(_ item: DriveItem) {
        try? FileManager.default.removeItem(at: localURL(for: item))
    }

    func listSavedFiles() -> [URL] {
        (try? FileManager.default.contentsOfDirectory(at: folderURL, includingPropertiesForKeys: [.fileSizeKey])) ?? []
    }
}
