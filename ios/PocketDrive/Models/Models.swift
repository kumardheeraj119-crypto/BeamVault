import Foundation

struct DriveItem: Identifiable, Codable, Hashable {
    var id: String { path }
    let name: String
    let path: String
    let isDirectory: Bool
    let size: Int64
    let modified: Double
    let mimeType: String
    let extensionName: String
    let category: String
    let itemCount: Int

    enum CodingKeys: String, CodingKey {
        case name, path, isDirectory, size, modified, mimeType
        case extensionName = "extension"
        case category, itemCount
    }
}

struct Breadcrumb: Identifiable, Codable, Hashable {
    var id: String { path }
    let name: String
    let path: String
}

struct StorageInfo: Codable {
    let totalBytes: Int64
    let usedBytes: Int64
    let freeBytes: Int64
    let driveUsedBytes: Int64
    let totalFiles: Int
    let totalFolders: Int
}

struct ServerHealth: Codable {
    let batteryPct: Int
    let charging: Bool
    let tempC: Double
    let status: String
    let lowBatteryAlert: Bool
    let nightModeActive: Bool?
}

struct ServerInfo: Codable {
    let name: String
    let ip: String
    let tailscaleIp: String?
    let port: Int
    let authRequired: Bool
    let jellyfinUrl: String?
    let nightModeActive: Bool?
    let trashCount: Int?
    let clipboardCount: Int?
    let familyEnabled: Bool?
    let health: ServerHealth?
    let androidVersion: String?
    let version: String?
    let storage: StorageInfo?
}

struct FileListResponse: Codable {
    let path: String
    let breadcrumbs: [Breadcrumb]
    let items: [DriveItem]
    let storage: StorageInfo?
}

struct ItemsOnlyResponse: Codable {
    let items: [DriveItem]
}

struct TrashEntry: Identifiable, Codable, Hashable {
    let id: String
    let name: String
    let originalPath: String
    let isDirectory: Bool
    let size: Int64
    let deletedAt: Double
}

struct TrashListResponse: Codable {
    let items: [TrashEntry]
}

struct ClipboardNote: Identifiable, Codable, Hashable {
    let id: String
    let text: String
    let sender: String
    let createdAt: Double
}

struct ClipboardListResponse: Codable {
    let items: [ClipboardNote]
}

struct ShareLinkResponse: Codable {
    let ok: Bool
    let token: String
    let url: String
    let expiresAt: Double
}

struct BackupCheckResponse: Codable {
    let folder: String
    let existingCount: Int
    let missing: [String]
}

struct ChunkStatusResponse: Codable {
    let received: [Int]
}

struct AuthResponse: Codable {
    let ok: Bool
    let token: String?
    let role: String?
    let userName: String?
    let homeFolder: String?
    let serverName: String?
    let error: String?
}

struct SavedServer: Identifiable, Codable, Equatable {
    var id: String { "\(host):\(port)" }
    var name: String
    var host: String
    var port: Int
    var pin: String
    var lastConnected: Date

    var displayURL: String {
        if host.hasPrefix("http://") || host.hasPrefix("https://") {
            return host
        }
        return "http://\(host):\(port)"
    }
}
