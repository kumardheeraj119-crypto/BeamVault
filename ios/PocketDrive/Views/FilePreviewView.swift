import AVFoundation
import AVKit
import SwiftUI

struct FilePreviewView: View {
    let item: DriveItem
    let client: DriveAPIClient
    let onRename: (String) async -> Void
    let onDelete: () async -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var textPreview: String?
    @State private var downloadedURL: URL?
    @State private var isDownloading = false
    @State private var isOfflineSaved = false
    @State private var guestLinkAlert: String?
    @State private var showShare = false
    @State private var showRename = false
    @State private var renameText = ""
    @State private var showDeleteConfirm = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 12) {
                contentArea
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color(.secondarySystemBackground))
                    .clipShape(RoundedRectangle(cornerRadius: 18))
                    .padding(.horizontal)

                // Guest Share Link + Save Offline quick row
                HStack(spacing: 10) {
                    Button {
                        Task {
                            if let res = try? await client.createGuestShare(path: item.path, minutes: 60) {
                                UIPasteboard.general.string = res.url
                                guestLinkAlert = "Copied 1-hour guest link (no PIN required):\n\n\(res.url)"
                            }
                        }
                    } label: {
                        Label("1-Hr Link", systemImage: "link.badge.plus")
                            .font(.caption.bold())
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                            .background(Color(.secondarySystemBackground))
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                    }

                    Button {
                        Task {
                            if isOfflineSaved {
                                OfflineStore.shared.removeOffline(item)
                                isOfflineSaved = false
                            } else if (try? await OfflineStore.shared.saveOffline(item: item, client: client)) != nil {
                                isOfflineSaved = true
                            }
                        }
                    } label: {
                        Label(isOfflineSaved ? "Saved Offline" : "Save Offline", systemImage: isOfflineSaved ? "checkmark.icloud.fill" : "icloud.and.arrow.down")
                            .font(.caption.bold())
                            .foregroundColor(isOfflineSaved ? .green : .blue)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                            .background(Color(.secondarySystemBackground))
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                    }
                }
                .padding(.horizontal)

                HStack(spacing: 12) {
                    Button {
                        renameText = item.name
                        showRename = true
                    } label: {
                        Label("Rename", systemImage: "pencil")
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .background(Color(.secondarySystemBackground))
                            .clipShape(RoundedRectangle(cornerRadius: 14))
                    }

                    Button {
                        Task { await prepareShare() }
                    } label: {
                        HStack {
                            if isDownloading { ProgressView() }
                            Label("Save / Share", systemImage: "square.and.arrow.up")
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .background(Color(red: 10/255, green: 132/255, blue: 255/255))
                        .foregroundColor(.white)
                        .clipShape(RoundedRectangle(cornerRadius: 14))
                    }
                    .disabled(isDownloading)
                }
                .padding(.horizontal)
                .padding(.bottom, 12)
            }
            .navigationTitle(item.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() } }
                ToolbarItem(placement: .destructiveAction) {
                    Button(role: .destructive) { showDeleteConfirm = true } label: { Image(systemName: "trash") }
                }
            }
            .task {
                isOfflineSaved = OfflineStore.shared.isSavedOffline(item)
                if item.category == "audio" || item.category == "video" {
                    try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
                    try? AVAudioSession.sharedInstance().setActive(true)
                }
                await loadTextIfNeeded()
            }
            .sheet(isPresented: $showShare) {
                if let url = downloadedURL { ActivityShareSheet(items: [url]) }
            }
            .alert("Guest Share Link", isPresented: Binding(get: { guestLinkAlert != nil }, set: { if !$0 { guestLinkAlert = nil } })) {
                Button("OK") { guestLinkAlert = nil }
            } message: {
                Text(guestLinkAlert ?? "")
            }
            .alert("Rename File", isPresented: $showRename) {
                TextField("New name", text: $renameText)
                Button("Save") { Task { await onRename(renameText); dismiss() } }
                Button("Cancel", role: .cancel) {}
            }
            .confirmationDialog("Move \"\(item.name)\" to Trash?", isPresented: $showDeleteConfirm, titleVisibility: .visible) {
                Button("Move to Trash (30 days)", role: .destructive) { Task { await onDelete(); dismiss() } }
            }
        }
    }

    @ViewBuilder
    private var contentArea: some View {
        let localOffline = OfflineStore.shared.localURL(for: item)
        let url = isOfflineSaved && FileManager.default.fileExists(atPath: localOffline.path)
            ? localOffline
            : client.downloadURL(for: item.path)
        switch item.category {
        case "image":
            AsyncImage(url: url) { phase in
                if let img = phase.image { img.resizable().scaledToFit().padding(8) }
                else if phase.error != nil { Label("Could not load image", systemImage: "photo.badge.exclamationmark").foregroundColor(.secondary) }
                else { ProgressView("Loading image...") }
            }
        case "video", "audio":
            VideoPlayer(player: AVPlayer(url: url))
                .clipShape(RoundedRectangle(cornerRadius: 14))
        default:
            if let text = textPreview {
                ScrollView {
                    Text(text).font(.system(.footnote, design: .monospaced)).frame(maxWidth: .infinity, alignment: .leading).padding()
                }
            } else {
                VStack(spacing: 12) {
                    IOSCategoryBadge(category: item.category, size: 68)
                    Text(item.name).font(.headline).multilineTextAlignment(.center).padding(.horizontal)
                    Text(Formatters.bytes(item.size)).font(.subheadline).foregroundColor(.secondary)
                    Text("Tap Save Offline or Save / Share to open anytime.").font(.caption).foregroundColor(.secondary).multilineTextAlignment(.center).padding(.horizontal, 24)
                }
            }
        }
    }

    private func loadTextIfNeeded() async {
        let ext = item.extensionName.lowercased()
        guard ["txt", "md", "csv", "json", "xml", "log"].contains(ext) else { return }
        if let (data, _) = try? await URLSession.shared.data(from: client.downloadURL(for: item.path)) {
            textPreview = String(decoding: data.prefix(50_000), as: UTF8.self)
        }
    }

    private func prepareShare() async {
        isDownloading = true
        defer { isDownloading = false }
        if let local = try? await client.downloadToTempFile(item: item) {
            downloadedURL = local
            showShare = true
        }
    }
}

struct ActivityShareSheet: UIViewControllerRepresentable {
    let items: [Any]
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }
    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}
