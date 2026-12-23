import Foundation

struct JellyfinLibrary: Identifiable, Codable, Hashable {
    let id: String
    let name: String
    let collectionType: String?

    enum CodingKeys: String, CodingKey {
        case id = "Id"
        case name = "Name"
        case collectionType = "CollectionType"
    }
}

struct JellyfinItem: Identifiable, Codable, Hashable {
    let id: String
    let name: String
    let type: String?
    let productionYear: Int?
    let communityRating: Double?
    let runTimeTicks: Int64?
    let overview: String?

    enum CodingKeys: String, CodingKey {
        case id = "Id"
        case name = "Name"
        case type = "Type"
        case productionYear = "ProductionYear"
        case communityRating = "CommunityRating"
        case runTimeTicks = "RunTimeTicks"
        case overview = "Overview"
    }

    var isAudio: Bool { type == "Audio" }
    var isPlayable: Bool {
        type == "Movie" || type == "Episode" || type == "Video" || type == "Audio"
    }
    var runtimeMinutes: Int? {
        guard let ticks = runTimeTicks, ticks > 0 else { return nil }
        return Int(ticks / 600_000_000)
    }
}

private struct JellyfinAuthResult: Codable {
    struct JFUser: Codable {
        let id: String
        enum CodingKeys: String, CodingKey { case id = "Id" }
    }
    let user: JFUser
    let accessToken: String

    enum CodingKeys: String, CodingKey {
        case user = "User"
        case accessToken = "AccessToken"
    }
}

private struct JellyfinItemsEnvelope<T: Codable>: Codable {
    let items: [T]
    enum CodingKeys: String, CodingKey { case items = "Items" }
}

final class JellyfinClient {
    let serverURL: String
    private(set) var accessToken: String = ""
    private(set) var userId: String = ""
    private let session: URLSession

    init(rawURL: String) throws {
        var clean = rawURL.trimmingCharacters(in: .whitespacesAndNewlines)
        while clean.hasSuffix("/") { clean.removeLast() }
        if !clean.isEmpty && !clean.hasPrefix("http://") && !clean.hasPrefix("https://") {
            clean = "http://\(clean)"
        }
        guard !clean.isEmpty, URL(string: clean) != nil else {
            throw URLError(.badURL)
        }
        self.serverURL = clean
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 12
        self.session = URLSession(configuration: cfg)
    }

    private func authHeader(withToken: Bool = false) -> String {
        var hdr = "MediaBrowser Client=\"BeamVault-iOS\", Device=\"iPhone\", DeviceId=\"beamvault-ios-device\", Version=\"2.0.0\""
        if withToken && !accessToken.isEmpty {
            hdr += ", Token=\"\(accessToken)\""
        }
        return hdr
    }

    func signIn(username: String, password: String) async throws {
        guard let url = URL(string: "\(serverURL)/Users/AuthenticateByName") else { throw URLError(.badURL) }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue(authHeader(withToken: false), forHTTPHeaderField: "X-Emby-Authorization")
        req.httpBody = try JSONSerialization.data(withJSONObject: ["Username": username, "Pw": password])

        let (data, resp) = try await session.data(for: req)
        guard let http = resp as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw NSError(domain: "Jellyfin", code: 401, userInfo: [NSLocalizedDescriptionKey: "Invalid Jellyfin username or password."])
        }
        let result = try JSONDecoder().decode(JellyfinAuthResult.self, from: data)
        self.userId = result.user.id
        self.accessToken = result.accessToken
    }

    func fetchLibraries() async throws -> [JellyfinLibrary] {
        let url = URL(string: "\(serverURL)/Users/\(userId)/Views")!
        let env: JellyfinItemsEnvelope<JellyfinLibrary> = try await getJSON(url: url)
        return env.items
    }

    func fetchLatest(limit: Int = 24) async throws -> [JellyfinItem] {
        var comps = URLComponents(string: "\(serverURL)/Users/\(userId)/Items/Latest")!
        comps.queryItems = [
            URLQueryItem(name: "Limit", value: "\(limit)"),
            URLQueryItem(name: "Fields", value: "Overview,ProductionYear,CommunityRating,RunTimeTicks")
        ]
        let (data, resp) = try await session.data(for: authedRequest(url: comps.url!))
        try checkOK(resp)
        return try JSONDecoder().decode([JellyfinItem].self, from: data)
    }

    func fetchItems(parentId: String, search: String = "") async throws -> [JellyfinItem] {
        var comps = URLComponents(string: "\(serverURL)/Users/\(userId)/Items")!
        var query = [
            URLQueryItem(name: "Recursive", value: "true"),
            URLQueryItem(name: "IncludeItemTypes", value: "Movie,Series,Episode,Video,Audio"),
            URLQueryItem(name: "Fields", value: "Overview,ProductionYear,CommunityRating,RunTimeTicks"),
            URLQueryItem(name: "Limit", value: "60")
        ]
        if !parentId.isEmpty { query.append(URLQueryItem(name: "ParentId", value: parentId)) }
        if !search.isEmpty { query.append(URLQueryItem(name: "SearchTerm", value: search)) }
        comps.queryItems = query
        let env: JellyfinItemsEnvelope<JellyfinItem> = try await getJSON(url: comps.url!)
        return env.items
    }

    func posterURL(for itemId: String) -> URL? {
        URL(string: "\(serverURL)/Items/\(itemId)/Images/Primary?maxWidth=420&quality=90")
    }

    func streamURL(for item: JellyfinItem) -> URL? {
        let endpoint = item.isAudio ? "Audio" : "Videos"
        return URL(string: "\(serverURL)/\(endpoint)/\(item.id)/stream?static=true&api_key=\(accessToken)")
    }

    private func authedRequest(url: URL) -> URLRequest {
        var req = URLRequest(url: url)
        req.setValue(authHeader(withToken: true), forHTTPHeaderField: "X-Emby-Authorization")
        return req
    }

    private func getJSON<T: Decodable>(url: URL) async throws -> T {
        let (data, resp) = try await session.data(for: authedRequest(url: url))
        try checkOK(resp)
        return try JSONDecoder().decode(T.self, from: data)
    }

    private func checkOK(_ resp: URLResponse) throws {
        guard let http = resp as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw NSError(domain: "Jellyfin", code: 500, userInfo: [NSLocalizedDescriptionKey: "Could not load Jellyfin data."])
        }
    }
}
