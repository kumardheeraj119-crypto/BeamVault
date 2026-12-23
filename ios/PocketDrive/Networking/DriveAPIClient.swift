import Foundation

enum DriveAPIError: LocalizedError {
    case invalidURL
    case pinRequired
    case invalidPIN
    case serverError(String)

    var errorDescription: String? {
        switch self {
        case .invalidURL:
            return "Invalid IP address or port. Example: 192.168.1.50"
        case .pinRequired:
            return "This BeamVault server requires a PIN."
        case .invalidPIN:
            return "Incorrect PIN. Please check the PIN on your Android phone."
        case .serverError(let msg):
            return msg
        }
    }
}

final class DriveAPIClient {
    let baseURL: String
    private(set) var token: String = ""
    private(set) var serverName: String = "BeamVault"

    private let session: URLSession

    init(host: String, port: Int) throws {
        var clean = host.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { throw DriveAPIError.invalidURL }
        if clean.hasPrefix("http://") || clean.hasPrefix("https://") {
            while clean.hasSuffix("/") { clean.removeLast() }
            self.baseURL = clean
        } else {
            self.baseURL = "http://\(clean):\(port)"
        }
        guard URL(string: self.baseURL) != nil else { throw DriveAPIError.invalidURL }

        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 10
        config.timeoutIntervalForResource = 120
        config.httpAdditionalHeaders = ["User-Agent": "BeamVault-iOS/2.0"]
        self.session = URLSession(configuration: config)
    }

    func fetchInfo() async throws -> ServerInfo {
        let info: ServerInfo = try await getJSON(path: "/api/info")
        self.serverName = info.name
        return info
    }

    func authenticate(pin: String) async throws {
        let body = try JSONSerialization.data(withJSONObject: ["pin": pin])
        do {
            let res: AuthResponse = try await postJSON(path: "/api/auth", body: body)
            guard res.ok else { throw DriveAPIError.invalidPIN }
            self.token = res.token ?? ""
            if let name = res.serverName { self.serverName = name }
        } catch DriveAPIError.pinRequired {
            throw DriveAPIError.invalidPIN
        }
    }

    func listFiles(path: String, sort: String = "name", dir: String = "asc") async throws -> FileListResponse {
        var comps = URLComponents(string: baseURL + "/api/files")!
        comps.queryItems = [
            URLQueryItem(name: "path", value: path),
            URLQueryItem(name: "sort", value: sort),
            URLQueryItem(name: "dir", value: dir)
        ]
        return try await perform(request(url: comps.url!))
    }

    func recentFiles(limit: Int = 40) async throws -> [DriveItem] {
        var comps = URLComponents(string: baseURL + "/api/recent")!
        comps.queryItems = [URLQueryItem(name: "limit", value: "\(limit)")]
        let res: ItemsOnlyResponse = try await perform(request(url: comps.url!))
        return res.items
    }

    func search(query: String) async throws -> [DriveItem] {
        var comps = URLComponents(string: baseURL + "/api/search")!
        comps.queryItems = [URLQueryItem(name: "q", value: query)]
        let res: ItemsOnlyResponse = try await perform(request(url: comps.url!))
        return res.items
    }

    func createFolder(parentPath: String, name: String) async throws {
        let body = try JSONSerialization.data(withJSONObject: ["path": parentPath, "name": name])
        _ = try await postRaw(path: "/api/folder", body: body)
    }

    func rename(path: String, newName: String) async throws {
        let body = try JSONSerialization.data(withJSONObject: ["path": path, "newName": newName])
        _ = try await postRaw(path: "/api/rename", body: body)
    }

    func delete(paths: [String]) async throws {
        let body = try JSONSerialization.data(withJSONObject: ["paths": paths])
        _ = try await postRaw(path: "/api/delete", body: body)
    }

    func upload(data: Data, fileName: String, toFolder folderPath: String) async throws {
        var comps = URLComponents(string: baseURL + "/api/upload")!
        comps.queryItems = [URLQueryItem(name: "path", value: folderPath)]
        var req = request(url: comps.url!, method: "POST")
        req.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type")
        let encodedName = fileName.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? fileName
        req.setValue(encodedName, forHTTPHeaderField: "X-File-Name")
        req.httpBody = data

        let (_, response) = try await session.data(for: req)
        try validate(response: response)
    }

    func downloadURL(for path: String, forceDownload: Bool = false) -> URL {
        var comps = URLComponents(string: baseURL + "/api/download")!
        var items = [
            URLQueryItem(name: "path", value: path),
            URLQueryItem(name: "download", value: forceDownload ? "1" : "0")
        ]
        if !token.isEmpty {
            items.append(URLQueryItem(name: "token", value: token))
        }
        comps.queryItems = items
        return comps.url!
    }

    func downloadToTempFile(item: DriveItem) async throws -> URL {
        let url = downloadURL(for: item.path, forceDownload: true)
        let (tempURL, response) = try await session.download(from: url)
        try validate(response: response)
        let dest = FileManager.default.temporaryDirectory.appendingPathComponent(item.name)
        try? FileManager.default.removeItem(at: dest)
        try FileManager.default.moveItem(at: tempURL, to: dest)
        return dest
    }

    func thumbURL(for path: String, size: Int = 320) -> URL {
        var comps = URLComponents(string: baseURL + "/api/thumb")!
        var items = [URLQueryItem(name: "path", value: path), URLQueryItem(name: "size", value: "\(size)")]
        if !token.isEmpty { items.append(URLQueryItem(name: "token", value: token)) }
        comps.queryItems = items
        return comps.url!
    }

    func uploadChunked(data: Data, fileName: String, toFolder folderPath: String, chunkSize: Int = 1024 * 1024) async throws {
        if data.count <= chunkSize * 2 {
            try await upload(data: data, fileName: fileName, toFolder: folderPath)
            return
        }
        let rawId = "\(fileName)_\(data.count)".filter { $0.isLetter || $0.isNumber || $0 == "_" || $0 == "-" }
        let uploadId = String(rawId.prefix(40))
        var statusComps = URLComponents(string: baseURL + "/api/upload/status")!
        statusComps.queryItems = [URLQueryItem(name: "uploadId", value: uploadId)]
        let existing: Set<Int> = (try? await perform(request(url: statusComps.url!)) as ChunkStatusResponse).map { Set($0.received) } ?? []

        let total = Int(ceil(Double(data.count) / Double(chunkSize)))
        for idx in 0..<total {
            if existing.contains(idx) { continue }
            let start = idx * chunkSize
            let end = min(data.count, start + chunkSize)
            let chunk = data.subdata(in: start..<end)
            var comps = URLComponents(string: baseURL + "/api/upload/chunk")!
            comps.queryItems = [
                URLQueryItem(name: "uploadId", value: uploadId),
                URLQueryItem(name: "path", value: folderPath),
                URLQueryItem(name: "filename", value: fileName),
                URLQueryItem(name: "index", value: "\(idx)"),
                URLQueryItem(name: "total", value: "\(total)")
            ]
            var req = request(url: comps.url!, method: "POST")
            req.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type")
            req.httpBody = chunk
            let (_, resp) = try await session.data(for: req)
            try validate(response: resp)
        }
    }

    func checkBackupMissing(folder: String = "Photos/iPhone Backup", signatures: [String]) async throws -> Set<String> {
        let body = try JSONSerialization.data(withJSONObject: ["folder": folder, "signatures": signatures])
        let res: BackupCheckResponse = try await postJSON(path: "/api/backup/check", body: body)
        return Set(res.missing.map { $0.lowercased() })
    }

    func listTrash() async throws -> [TrashEntry] {
        let res: TrashListResponse = try await getJSON(path: "/api/trash")
        return res.items
    }

    func restoreTrash(id: String) async throws {
        let body = try JSONSerialization.data(withJSONObject: ["id": id])
        _ = try await postRaw(path: "/api/trash/restore", body: body)
    }

    func emptyTrash() async throws {
        _ = try await postRaw(path: "/api/trash/empty", body: Data("{}".utf8))
    }

    func createGuestShare(path: String, minutes: Int = 60) async throws -> ShareLinkResponse {
        let body = try JSONSerialization.data(withJSONObject: ["path": path, "minutes": minutes])
        return try await postJSON(path: "/api/share", body: body)
    }

    func listClipboard() async throws -> [ClipboardNote] {
        let res: ClipboardListResponse = try await getJSON(path: "/api/clipboard")
        return res.items
    }

    func sendClipboard(text: String) async throws {
        let body = try JSONSerialization.data(withJSONObject: ["text": text, "sender": "iPhone"])
        _ = try await postRaw(path: "/api/clipboard", body: body)
    }

    func refreshJellyfinLibrary() async throws {
        _ = try await postRaw(path: "/api/jellyfin/refresh", body: Data("{}".utf8))
    }

    private func getJSON<T: Decodable>(path: String) async throws -> T {
        guard let url = URL(string: baseURL + path) else { throw DriveAPIError.invalidURL }
        return try await perform(request(url: url))
    }

    private func postJSON<T: Decodable>(path: String, body: Data) async throws -> T {
        guard let url = URL(string: baseURL + path) else { throw DriveAPIError.invalidURL }
        var req = request(url: url, method: "POST")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = body
        return try await perform(req)
    }

    private func postRaw(path: String, body: Data) async throws -> Data {
        guard let url = URL(string: baseURL + path) else { throw DriveAPIError.invalidURL }
        var req = request(url: url, method: "POST")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = body
        let (data, response) = try await session.data(for: req)
        try validate(response: response)
        return data
    }

    private func request(url: URL, method: String = "GET") -> URLRequest {
        var req = URLRequest(url: url)
        req.httpMethod = method
        if !token.isEmpty {
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        return req
    }

    private func perform<T: Decodable>(_ req: URLRequest) async throws -> T {
        let (data, response) = try await session.data(for: req)
        try validate(response: response)
        return try JSONDecoder().decode(T.self, from: data)
    }

    private func validate(response: URLResponse) throws {
        guard let http = response as? HTTPURLResponse else {
            throw DriveAPIError.serverError("No response from server")
        }
        if http.statusCode == 401 {
            throw DriveAPIError.pinRequired
        }
        if http.statusCode >= 400 {
            throw DriveAPIError.serverError("Server returned error \(http.statusCode)")
        }
    }
}
