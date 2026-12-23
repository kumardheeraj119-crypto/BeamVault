import AVKit
import SwiftUI

struct JellyfinView: View {
    let defaultServerURL: String

    @State private var urlInput: String = ""
    @State private var usernameInput: String = ""
    @State private var passwordInput: String = ""
    @State private var client: JellyfinClient?
    @State private var libraries: [JellyfinLibrary] = []
    @State private var selectedLibraryId: String = "latest"
    @State private var items: [JellyfinItem] = []
    @State private var searchQuery: String = ""
    @State private var isLoading = false
    @State private var errorMsg: String?
    @State private var playingItem: JellyfinItem?

    private let jfGradient = LinearGradient(
        colors: [
            Color(red: 168/255, green: 85/255, blue: 247/255),
            Color(red: 6/255, green: 182/255, blue: 212/255)
        ],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

    private let cols = [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)]

    var body: some View {
        NavigationStack {
            Group {
                if client == nil {
                    loginView
                } else {
                    libraryView
                }
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Jellyfin")
            .onAppear {
                if urlInput.isEmpty {
                    let saved = UserDefaults.standard.string(forKey: "pd_jellyfin_url") ?? ""
                    urlInput = !saved.isEmpty ? saved : defaultServerURL
                }
            }
            .sheet(item: $playingItem) { item in
                if let c = client, let url = c.streamURL(for: item) {
                    NavigationStack {
                        VideoPlayer(player: AVPlayer(url: url))
                            .ignoresSafeArea(edges: .bottom)
                            .navigationTitle(item.name)
                            .navigationBarTitleDisplayMode(.inline)
                            .toolbar {
                                ToolbarItem(placement: .cancellationAction) {
                                    Button("Done") { playingItem = nil }
                                }
                            }
                    }
                }
            }
        }
    }

    private var loginView: some View {
        ScrollView {
            VStack(spacing: 18) {
                VStack(spacing: 10) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 24, style: .continuous)
                            .fill(jfGradient)
                            .frame(width: 78, height: 78)
                            .shadow(color: Color.purple.opacity(0.32), radius: 16, y: 6)
                        Image(systemName: "play.tv.fill")
                            .font(.system(size: 36, weight: .bold))
                            .foregroundColor(.white)
                    }
                    Text("Jellyfin Media Hub")
                        .font(.title2.bold())
                    Text("Stream Movies, Shows & Music from your Jellyfin server directly inside BeamVault.")
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal)
                }
                .padding(.top, 20)

                VStack(alignment: .leading, spacing: 12) {
                    Text("Jellyfin Server URL")
                        .font(.caption.bold())
                        .foregroundColor(.secondary)
                    TextField("http://192.168.1.50:8096", text: $urlInput)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .padding(13)
                        .background(Color(.secondarySystemBackground))
                        .clipShape(RoundedRectangle(cornerRadius: 14))

                    Text("Username")
                        .font(.caption.bold())
                        .foregroundColor(.secondary)
                    TextField("Your Jellyfin username", text: $usernameInput)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .padding(13)
                        .background(Color(.secondarySystemBackground))
                        .clipShape(RoundedRectangle(cornerRadius: 14))

                    Text("Password")
                        .font(.caption.bold())
                        .foregroundColor(.secondary)
                    SecureField("Password (leave blank if none)", text: $passwordInput)
                        .padding(13)
                        .background(Color(.secondarySystemBackground))
                        .clipShape(RoundedRectangle(cornerRadius: 14))

                    if let err = errorMsg {
                        Text(err)
                            .font(.footnote)
                            .foregroundColor(.red)
                            .padding(10)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Color.red.opacity(0.1))
                            .clipShape(RoundedRectangle(cornerRadius: 10))
                    }

                    Button {
                        Task { await connect() }
                    } label: {
                        HStack {
                            if isLoading { ProgressView().tint(.white) }
                            Image(systemName: "play.fill")
                            Text(isLoading ? "Signing in..." : "Connect to Jellyfin")
                                .font(.headline)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .background(jfGradient)
                        .foregroundColor(.white)
                        .clipShape(RoundedRectangle(cornerRadius: 18))
                        .shadow(color: Color.purple.opacity(0.28), radius: 10, y: 5)
                    }
                    .disabled(isLoading || urlInput.trimmingCharacters(in: .whitespaces).isEmpty || usernameInput.trimmingCharacters(in: .whitespaces).isEmpty)
                }
                .padding(18)
                .background(Color(.systemBackground))
                .clipShape(RoundedRectangle(cornerRadius: 24))
                .shadow(color: .black.opacity(0.05), radius: 12, y: 4)
                .padding(.horizontal)
            }
            .padding(.bottom, 32)
        }
    }

    private var libraryView: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                // Hero banner
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Jellyfin Connected")
                            .font(.headline.bold())
                            .foregroundColor(.white)
                        Text(client?.serverURL ?? "")
                            .font(.caption)
                            .foregroundColor(.white.opacity(0.88))
                            .lineLimit(1)
                    }
                    Spacer()
                    Button("Sign Out") {
                        client = nil
                        items = []
                        libraries = []
                    }
                    .font(.caption.bold())
                    .foregroundColor(.white)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(Color.white.opacity(0.22))
                    .clipShape(Capsule())
                }
                .padding(16)
                .background(jfGradient)
                .clipShape(RoundedRectangle(cornerRadius: 20))
                .padding(.horizontal)

                // Library filter pills
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        pillButton(id: "latest", title: "Latest")
                        ForEach(libraries) { lib in
                            pillButton(id: lib.id, title: lib.name)
                        }
                    }
                    .padding(.horizontal)
                }

                if isLoading && items.isEmpty {
                    ProgressView("Loading media...")
                        .frame(maxWidth: .infinity)
                        .padding(.top, 50)
                } else if items.isEmpty {
                    Text("No media items found.")
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                        .frame(maxWidth: .infinity)
                        .padding(.top, 50)
                } else {
                    LazyVGrid(columns: cols, spacing: 12) {
                        ForEach(items) { item in
                            Button {
                                if item.isPlayable { playingItem = item }
                            } label: {
                                posterCard(item)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal)
                }
            }
            .padding(.top, 8)
            .padding(.bottom, 32)
        }
        .searchable(text: $searchQuery, prompt: "Search movies, shows, music...")
        .onChange(of: searchQuery) { _ in Task { await loadMedia() } }
        .refreshable { await loadMedia() }
    }

    private func pillButton(id: String, title: String) -> some View {
        let active = selectedLibraryId == id
        return Button {
            selectedLibraryId = id
            Task { await loadMedia() }
        } label: {
            Text(title)
                .font(.caption.bold())
                .foregroundColor(active ? .white : .primary)
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(active ? AnyShapeStyle(jfGradient) : AnyShapeStyle(Color(.systemBackground)))
                .clipShape(Capsule())
                .shadow(color: .black.opacity(0.04), radius: 4, y: 2)
        }
    }

    private func posterCard(_ item: JellyfinItem) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            ZStack(alignment: .bottomTrailing) {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(Color(.secondarySystemBackground))
                    .frame(height: 185)
                    .overlay {
                        if let c = client, let poster = c.posterURL(for: item.id) {
                            AsyncImage(url: poster) { phase in
                                if let img = phase.image {
                                    img.resizable().scaledToFill()
                                } else {
                                    Image(systemName: item.isAudio ? "music.note" : "film.fill")
                                        .font(.largeTitle)
                                        .foregroundColor(.secondary)
                                }
                            }
                        }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))

                if let rating = item.communityRating {
                    Text(String(format: "★ %.1f", rating))
                        .font(.caption2.bold())
                        .foregroundColor(.white)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(Color.black.opacity(0.68))
                        .clipShape(Capsule())
                        .padding(8)
                }
            }

            Text(item.name)
                .font(.caption.bold())
                .foregroundColor(.primary)
                .lineLimit(1)

            HStack(spacing: 6) {
                if let yr = item.productionYear {
                    Text(String(yr))
                }
                if let mins = item.runtimeMinutes {
                    Text("• \(mins)m")
                }
            }
            .font(.caption2)
            .foregroundColor(.secondary)
        }
        .padding(8)
        .background(Color(.systemBackground))
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .shadow(color: .black.opacity(0.05), radius: 8, y: 3)
    }

    private func connect() async {
        errorMsg = nil
        isLoading = true
        defer { isLoading = false }
        do {
            let jf = try JellyfinClient(rawURL: urlInput)
            try await jf.signIn(username: usernameInput.trimmingCharacters(in: .whitespaces), password: passwordInput)
            UserDefaults.standard.set(jf.serverURL, forKey: "pd_jellyfin_url")
            self.client = jf
            self.libraries = try await jf.fetchLibraries()
            self.selectedLibraryId = "latest"
            await loadMedia()
        } catch {
            self.errorMsg = error.localizedDescription
        }
    }

    private func loadMedia() async {
        guard let c = client else { return }
        isLoading = true
        defer { isLoading = false }
        do {
            let q = searchQuery.trimmingCharacters(in: .whitespaces)
            if !q.isEmpty {
                items = try await c.fetchItems(parentId: "", search: q)
            } else if selectedLibraryId == "latest" {
                items = try await c.fetchLatest(limit: 24)
            } else {
                items = try await c.fetchItems(parentId: selectedLibraryId)
            }
        } catch {
            errorMsg = error.localizedDescription
        }
    }
}
