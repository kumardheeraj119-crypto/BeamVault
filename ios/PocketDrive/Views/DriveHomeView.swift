import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

struct DriveHomeView: View {
    let client: DriveAPIClient
    let server: SavedServer
    let onDisconnect: () -> Void

    enum Tab { case home, files, jellyfin, server }

    @State private var activeTab: Tab = .home
    @State private var currentPath: String = ""
    @State private var breadcrumbs: [Breadcrumb] = [Breadcrumb(name: "My Drive", path: "")]
    @State private var items: [DriveItem] = []
    @State private var storageInfo: StorageInfo?
    @State private var serverInfo: ServerInfo?
    @State private var discoveredJellyfinURL: String = ""
    @State private var searchQuery: String = ""
    @State private var selectedCategory: String = ""
    @State private var isGridView: Bool = false
    @State private var sortOption: String = "name:asc"
    @State private var isLoading: Bool = false
    @State private var statusBanner: String?

    @State private var previewItem: DriveItem?
    @State private var showAddSheet = false
    @State private var showFileImporter = false
    @State private var showPhotoPicker = false
    @State private var showBackupPicker = false
    @State private var selectedPhotos: [PhotosPickerItem] = []
    @State private var backupPhotos: [PhotosPickerItem] = []
    @State private var showNewFolderAlert = false
    @State private var newFolderName = ""
    @State private var itemToManage: DriveItem?
    @State private var showItemActions = false

    @State private var showTrashSheet = false
    @State private var trashEntries: [TrashEntry] = []
    @State private var showClipboardSheet = false
    @State private var clipboardNotes: [ClipboardNote] = []
    @State private var clipboardInput = ""

    private let gridCols = [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)]
    private let quickCats: [(key: String, label: String)] = [
        ("image", "Photos"), ("video", "Videos"), ("audio", "Music"),
        ("document", "Docs"), ("pdf", "PDFs"), ("archive", "Archives")
    ]

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            TabView(selection: $activeTab) {
                driveContent(isRecent: true)
                    .tabItem { Label("Home", systemImage: "house.fill") }
                    .tag(Tab.home)

                driveContent(isRecent: false)
                    .tabItem { Label("Files", systemImage: "folder.fill") }
                    .tag(Tab.files)

                JellyfinView(defaultServerURL: discoveredJellyfinURL.isEmpty ? "http://\(server.host):8096" : discoveredJellyfinURL)
                    .tabItem { Label("Jellyfin", systemImage: "play.tv.fill") }
                    .tag(Tab.jellyfin)

                serverInfoTab
                    .tabItem { Label("Server", systemImage: "server.rack") }
                    .tag(Tab.server)
            }
            .tint(Color(red: 10/255, green: 132/255, blue: 255/255))

            if activeTab == .home || activeTab == .files {
                Button { showAddSheet = true } label: {
                    Image(systemName: "plus")
                        .font(.title2.bold())
                        .foregroundColor(.white)
                        .frame(width: 58, height: 58)
                        .background(LinearGradient(colors: [Color(red: 10/255, green: 132/255, blue: 255/255), Color(red: 94/255, green: 92/255, blue: 230/255)], startPoint: .topLeading, endPoint: .bottomTrailing))
                        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                        .shadow(color: Color.blue.opacity(0.35), radius: 14, y: 6)
                }
                .padding(.trailing, 18)
                .padding(.bottom, 68)
            }
        }
        .task { await reload() }
        .onChange(of: activeTab) { _ in Task { await reload() } }
        .onChange(of: searchQuery) { _ in Task { await reload() } }
        .onChange(of: sortOption) { _ in Task { await reload() } }
        .onChange(of: selectedPhotos) { newItems in
            guard !newItems.isEmpty else { return }
            Task { await uploadSelectedPhotos(newItems, toFolder: activeTab == .files ? currentPath : "", skipDuplicates: false) }
        }
        .onChange(of: backupPhotos) { newItems in
            guard !newItems.isEmpty else { return }
            Task { await uploadSelectedPhotos(newItems, toFolder: "Photos/iPhone Backup", skipDuplicates: true) }
        }
        .sheet(item: $previewItem) { item in
            FilePreviewView(
                item: item, client: client,
                onRename: { newName in try? await client.rename(path: item.path, newName: newName); await reload() },
                onDelete: { try? await client.delete(paths: [item.path]); await reload() }
            )
        }
        .sheet(isPresented: $showTrashSheet) { trashSheetView }
        .sheet(isPresented: $showClipboardSheet) { clipboardSheetView }
        .confirmationDialog("Add to BeamVault", isPresented: $showAddSheet, titleVisibility: .visible) {
            Button("Upload Photos / Videos") { showPhotoPicker = true }
            Button("Backup Photos (Skip Duplicates)") { showBackupPicker = true }
            Button("Upload Files (Resumable)") { showFileImporter = true }
            Button("Create New Folder") { newFolderName = ""; showNewFolderAlert = true }
        }
        .confirmationDialog(itemToManage?.name ?? "Options", isPresented: $showItemActions, titleVisibility: .visible) {
            if let item = itemToManage {
                Button(item.isDirectory ? "Open Folder" : "Preview / Download") { handleTap(item) }
                Button("Move to Trash (30 days)", role: .destructive) {
                    Task { try? await client.delete(paths: [item.path]); await reload() }
                }
            }
        }
        .photosPicker(isPresented: $showPhotoPicker, selection: $selectedPhotos, maxSelectionCount: 25)
        .photosPicker(isPresented: $showBackupPicker, selection: $backupPhotos, maxSelectionCount: 50)
        .fileImporter(isPresented: $showFileImporter, allowedContentTypes: [.item], allowsMultipleSelection: true) { result in
            if case .success(let urls) = result { Task { await uploadImportedFiles(urls) } }
        }
        .alert("New Folder", isPresented: $showNewFolderAlert) {
            TextField("Folder name", text: $newFolderName)
            Button("Create") {
                let name = newFolderName.trimmingCharacters(in: .whitespaces)
                guard !name.isEmpty else { return }
                Task { try? await client.createFolder(parentPath: activeTab == .files ? currentPath : "", name: name); await reload() }
            }
            Button("Cancel", role: .cancel) {}
        }
    }

    private func driveContent(isRecent: Bool) -> some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if isRecent {
                        if let st = storageInfo {
                            gradientStorageCard(st).padding(.horizontal)
                        }
                        if let h = serverInfo?.health, h.lowBatteryAlert {
                            Label("Old Android server battery low (\(h.batteryPct)%) — plug in charger!", systemImage: "battery.25")
                                .font(.caption.bold())
                                .foregroundColor(.red)
                                .padding(10)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(Color.red.opacity(0.12))
                                .clipShape(RoundedRectangle(cornerRadius: 12))
                                .padding(.horizontal)
                        }
                        smartToolsStrip
                        categoryStrip
                    }

                    if !isRecent && searchQuery.isEmpty {
                        HStack {
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 4) {
                                    ForEach(Array(breadcrumbs.enumerated()), id: \.element.id) { idx, crumb in
                                        if idx > 0 { Image(systemName: "chevron.right").font(.caption2).foregroundColor(.secondary) }
                                        Button(crumb.name) { currentPath = crumb.path; Task { await reload() } }
                                            .font(.subheadline.bold())
                                            .foregroundColor(idx == breadcrumbs.count - 1 ? .primary : .secondary)
                                    }
                                }
                            }
                            Spacer()
                            Menu {
                                Button("Name (A–Z)") { sortOption = "name:asc" }
                                Button("Name (Z–A)") { sortOption = "name:desc" }
                                Button("Newest First") { sortOption = "date:desc" }
                                Button("Largest First") { sortOption = "size:desc" }
                            } label: {
                                Label("Sort", systemImage: "arrow.up.arrow.down")
                                    .font(.caption.bold())
                                    .padding(.horizontal, 10).padding(.vertical, 6)
                                    .background(Color(.systemBackground)).clipShape(Capsule())
                            }
                        }
                        .padding(.horizontal)
                    } else if isRecent {
                        Text(selectedCategory.isEmpty ? "Recent Files" : labelForCategory(selectedCategory))
                            .font(.headline).padding(.horizontal)
                    }

                    if let banner = statusBanner {
                        Text(banner).font(.caption.bold()).foregroundColor(.green)
                            .padding(.horizontal, 14).padding(.vertical, 9)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Color.green.opacity(0.14)).clipShape(RoundedRectangle(cornerRadius: 12))
                            .padding(.horizontal)
                    }

                    if isLoading && items.isEmpty {
                        ProgressView("Loading from \(server.host)...").frame(maxWidth: .infinity).padding(.top, 50)
                    } else if items.isEmpty {
                        VStack(spacing: 10) {
                            IOSCategoryBadge(category: "folder", size: 58)
                            Text("No files here yet").font(.headline)
                            Text("Tap Upload to add photos, videos, or documents.").font(.caption).foregroundColor(.secondary)
                        }
                        .frame(maxWidth: .infinity).padding(.vertical, 44)
                        .background(Color(.systemBackground)).clipShape(RoundedRectangle(cornerRadius: 22)).padding(.horizontal)
                    } else if isGridView {
                        LazyVGrid(columns: gridCols, spacing: 12) {
                            ForEach(items) { item in
                                DriveFileGridCard(item: item, client: client) { itemToManage = item; showItemActions = true }
                                    .onTapGesture { handleTap(item) }
                            }
                        }.padding(.horizontal)
                    } else {
                        LazyVStack(spacing: 8) {
                            ForEach(items) { item in
                                DriveFileRow(item: item) { itemToManage = item; showItemActions = true }
                                    .onTapGesture { handleTap(item) }
                            }
                        }.padding(.horizontal)
                    }
                }
                .padding(.top, 8).padding(.bottom, 100)
            }
            .background(Color(.systemGroupedBackground))
            .refreshable { await reload() }
            .searchable(text: $searchQuery, prompt: "Search photos, videos, docs...")
            .navigationTitle(isRecent ? server.name : "Files")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showAddSheet = true } label: {
                        Label("Upload", systemImage: "arrow.up.circle.fill").font(.subheadline.bold()).labelStyle(.titleAndIcon)
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { withAnimation(.spring(response: 0.28)) { isGridView.toggle() } } label: {
                        Image(systemName: isGridView ? "list.bullet" : "square.grid.2x2.fill")
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { onDisconnect() } label: {
                        Label("IP / PIN", systemImage: "lock.rotation")
                            .font(.caption.bold())
                    }
                }
            }
        }
    }

    private var smartToolsStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                toolChip("Backup Photos", systemImage: "icloud.and.arrow.up.fill") { showBackupPicker = true }
                toolChip("Trash (\(serverInfo?.trashCount ?? 0))", systemImage: "trash.fill") {
                    Task { trashEntries = (try? await client.listTrash()) ?? []; showTrashSheet = true }
                }
                toolChip("Clipboard", systemImage: "doc.on.clipboard.fill") {
                    Task { clipboardNotes = (try? await client.listClipboard()) ?? []; showClipboardSheet = true }
                }
                toolChip("Refresh Jellyfin", systemImage: "arrow.clockwise") {
                    Task {
                        do { try await client.refreshJellyfinLibrary(); flash("Jellyfin library refresh started!") }
                        catch { flash("Configure Jellyfin URL & API key on Android") }
                    }
                }
            }
            .padding(.horizontal)
        }
    }

    private func toolChip(_ title: String, systemImage: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: systemImage)
                .font(.caption.bold())
                .foregroundColor(.primary)
                .padding(.horizontal, 12).padding(.vertical, 8)
                .background(Color(.systemBackground))
                .clipShape(Capsule())
                .shadow(color: .black.opacity(0.04), radius: 5, y: 2)
        }
    }

    private func gradientStorageCard(_ st: StorageInfo) -> some View {
        let ratio = st.totalBytes > 0 ? Double(st.usedBytes) / Double(st.totalBytes) : 0.0
        return VStack(alignment: .leading, spacing: 9) {
            HStack {
                Text("My Cloud Space").font(.headline.bold()).foregroundColor(.white)
                Spacer()
                if let h = serverInfo?.health, h.batteryPct >= 0 {
                    Text("\(h.charging ? "⚡" : "🔋") \(h.batteryPct)%")
                        .font(.caption2.bold()).foregroundColor(.white)
                        .padding(.horizontal, 8).padding(.vertical, 4)
                        .background(Color.white.opacity(0.22)).clipShape(Capsule())
                }
                Text("\(Formatters.bytes(st.freeBytes)) free")
                    .font(.caption.bold()).foregroundColor(.white)
                    .padding(.horizontal, 10).padding(.vertical, 4)
                    .background(Color.white.opacity(0.22)).clipShape(Capsule())
            }
            ProgressView(value: min(max(ratio, 0.04), 1.0)).tint(.white).background(Color.white.opacity(0.25)).clipShape(Capsule())
            Text("BeamVault: \(Formatters.bytes(st.driveUsedBytes)) • \(st.totalFiles) files • \(OfflineStore.shared.listSavedFiles().count) offline")
                .font(.caption).foregroundColor(.white.opacity(0.9))
        }
        .padding(16)
        .background(LinearGradient(colors: [Color(red: 10/255, green: 132/255, blue: 255/255), Color(red: 79/255, green: 70/255, blue: 229/255), Color(red: 147/255, green: 51/255, blue: 234/255)], startPoint: .topLeading, endPoint: .bottomTrailing))
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .shadow(color: Color.indigo.opacity(0.28), radius: 14, y: 7)
    }

    private var categoryStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                ForEach(quickCats, id: \.key) { cat in
                    let isSelected = selectedCategory == cat.key
                    Button {
                        withAnimation { selectedCategory = isSelected ? "" : cat.key }
                        Task { await reload() }
                    } label: {
                        VStack(spacing: 5) {
                            IOSCategoryBadge(category: cat.key, size: 38)
                            Text(cat.label).font(.caption2.bold()).foregroundColor(.primary)
                        }
                        .frame(width: 74).padding(.vertical, 9)
                        .background(Color(.systemBackground))
                        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(isSelected ? Color.blue : Color(.separator).opacity(0.2), lineWidth: isSelected ? 2 : 1))
                    }.buttonStyle(.plain)
                }
            }.padding(.horizontal)
        }
    }

    private var serverInfoTab: some View {
        NavigationStack {
            List {
                Section("Connected Android Server") {
                    LabeledContent("Name", value: server.name)
                    LabeledContent("LAN URL", value: server.displayURL)
                    if let ts = serverInfo?.tailscaleIp, !ts.isEmpty {
                        LabeledContent("Tailscale (4G/5G)", value: "http://\(ts):\(server.port)")
                    }
                    LabeledContent("Offline Saved", value: "\(OfflineStore.shared.listSavedFiles().count) file(s)")
                }
                if let h = serverInfo?.health, h.batteryPct >= 0 {
                    Section("Server Phone Health") {
                        LabeledContent("Battery", value: "\(h.batteryPct)% (\(h.charging ? "Charging" : "On Battery"))")
                        LabeledContent("Temperature", value: String(format: "%.1f °C", h.tempC))
                        LabeledContent("Night Mode Sleep", value: (serverInfo?.nightModeActive ?? false) ? "Active" : "Standby")
                    }
                }
                if let st = storageInfo {
                    Section("Storage") {
                        LabeledContent("Total", value: Formatters.bytes(st.totalBytes))
                        LabeledContent("Free", value: Formatters.bytes(st.freeBytes))
                        LabeledContent("Drive Used", value: Formatters.bytes(st.driveUsedBytes))
                    }
                }
                Section {
                    Button(role: .destructive) { onDisconnect() } label: {
                        Label("Disconnect & Switch IP", systemImage: "rectangle.portrait.and.arrow.right")
                    }
                }
            }
            .navigationTitle("Server & Health")
        }
    }

    private var trashSheetView: some View {
        NavigationStack {
            List {
                if trashEntries.isEmpty {
                    Text("Recycle Bin is empty.").foregroundColor(.secondary)
                } else {
                    ForEach(trashEntries) { entry in
                        HStack {
                            VStack(alignment: .leading) {
                                Text(entry.name).font(.subheadline.bold())
                                Text("\(Formatters.bytes(entry.size)) • \(Formatters.relativeDate(epochMs: entry.deletedAt))")
                                    .font(.caption).foregroundColor(.secondary)
                            }
                            Spacer()
                            Button("Restore") {
                                Task {
                                    try? await client.restoreTrash(id: entry.id)
                                    trashEntries = (try? await client.listTrash()) ?? []
                                    await reload()
                                }
                            }.buttonStyle(.borderedProminent)
                        }
                    }
                }
            }
            .navigationTitle("Trash (30 Days)")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Done") { showTrashSheet = false } }
                ToolbarItem(placement: .destructiveAction) {
                    Button("Empty") { Task { try? await client.emptyTrash(); trashEntries = [] } }
                }
            }
        }
    }

    private var clipboardSheetView: some View {
        NavigationStack {
            VStack(spacing: 12) {
                HStack {
                    TextField("Share note or link with Android...", text: $clipboardInput)
                        .padding(12).background(Color(.secondarySystemBackground)).clipShape(RoundedRectangle(cornerRadius: 12))
                    Button("Send") {
                        let txt = clipboardInput.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !txt.isEmpty else { return }
                        Task {
                            try? await client.sendClipboard(text: txt)
                            clipboardInput = ""
                            clipboardNotes = (try? await client.listClipboard()) ?? []
                        }
                    }.buttonStyle(.borderedProminent)
                }.padding(.horizontal)

                List(clipboardNotes) { note in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(note.text).font(.subheadline)
                            Text("\(note.sender) • \(Formatters.relativeDate(epochMs: note.createdAt))")
                                .font(.caption).foregroundColor(.secondary)
                        }
                        Spacer()
                        Button("Copy") { UIPasteboard.general.string = note.text; flash("Copied!") }
                    }
                }
            }
            .padding(.top, 10)
            .navigationTitle("Clipboard Sync")
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Done") { showClipboardSheet = false } } }
        }
    }

    private func labelForCategory(_ key: String) -> String { quickCats.first(where: { $0.key == key })?.label ?? "Files" }

    private func handleTap(_ item: DriveItem) {
        if item.isDirectory {
            selectedCategory = ""; currentPath = item.path; activeTab = .files; searchQuery = ""
            Task { await reload() }
        } else { previewItem = item }
    }

    private func reload() async {
        isLoading = true; defer { isLoading = false }
        do {
            let trimmed = searchQuery.trimmingCharacters(in: .whitespaces)
            if !trimmed.isEmpty {
                items = try await client.search(query: trimmed)
            } else if activeTab == .home {
                let info = try await client.fetchInfo()
                serverInfo = info; storageInfo = info.storage
                if let jf = info.jellyfinUrl, !jf.isEmpty { discoveredJellyfinURL = jf }
                let recent = try await client.recentFiles(limit: 120)
                items = selectedCategory.isEmpty ? recent : recent.filter { $0.category == selectedCategory }
            } else if activeTab == .files {
                let parts = sortOption.split(separator: ":")
                let res = try await client.listFiles(path: currentPath, sort: String(parts.first ?? "name"), dir: String(parts.last ?? "asc"))
                items = res.items; breadcrumbs = res.breadcrumbs
                if let st = res.storage { storageInfo = st }
            }
        } catch { flash("Error: \(error.localizedDescription)") }
    }

    private func uploadSelectedPhotos(_ photos: [PhotosPickerItem], toFolder: String, skipDuplicates: Bool) async {
        flash(skipDuplicates ? "Checking duplicates..." : "Uploading \(photos.count) item(s)...")
        var uploaded = 0; var skipped = 0
        var staged: [(name: String, data: Data)] = []
        for (idx, p) in photos.enumerated() {
            if let data = try? await p.loadTransferable(type: Data.self) {
                let isVideo = p.supportedContentTypes.contains { $0.conforms(to: .movie) }
                let name = p.itemIdentifier.map { "\($0.replacingOccurrences(of: "/", with: "_")).\(isVideo ? "mov" : "jpg")" }
                    ?? "iPhone_\(Int(Date().timeIntervalSince1970))_\(idx + 1).\(isVideo ? "mov" : "jpg")"
                staged.append((name, data))
            }
        }
        var missingSet: Set<String>?
        if skipDuplicates {
            let sigs = staged.map { "\($0.name.lowercased())|\($0.data.count)" }
            missingSet = try? await client.checkBackupMissing(folder: toFolder, signatures: sigs)
        }
        for item in staged {
            let sig = "\(item.name.lowercased())|\(item.data.count)"
            if let missing = missingSet, !missing.contains(sig) { skipped += 1; continue }
            if (try? await client.uploadChunked(data: item.data, fileName: item.name, toFolder: toFolder)) != nil { uploaded += 1 }
        }
        selectedPhotos = []; backupPhotos = []
        flash(skipDuplicates ? "Backed up \(uploaded) new (\(skipped) skipped)" : "Uploaded \(uploaded) item(s)")
        await reload()
    }

    private func uploadImportedFiles(_ urls: [URL]) async {
        flash("Uploading \(urls.count) file(s)...")
        var uploaded = 0
        for url in urls {
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            if let data = try? Data(contentsOf: url),
               (try? await client.uploadChunked(data: data, fileName: url.lastPathComponent, toFolder: activeTab == .files ? currentPath : "")) != nil {
                uploaded += 1
            }
        }
        flash("Uploaded \(uploaded) file(s)")
        await reload()
    }

    private func flash(_ msg: String) {
        statusBanner = msg
        Task {
            try? await Task.sleep(nanoseconds: 2_800_000_000)
            if statusBanner == msg { statusBanner = nil }
        }
    }
}
