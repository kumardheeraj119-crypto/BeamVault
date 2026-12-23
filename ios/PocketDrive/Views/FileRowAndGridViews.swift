import SwiftUI

enum FileIconHelper {
    static func symbol(for category: String) -> String {
        switch category {
        case "folder": return "folder.fill"
        case "image": return "photo.fill"
        case "video": return "play.fill"
        case "audio": return "music.note"
        case "pdf": return "doc.richtext.fill"
        case "document": return "doc.text.fill"
        case "archive": return "archivebox.fill"
        default: return "doc.fill"
        }
    }

    static func gradient(for category: String) -> LinearGradient {
        let colors: [Color]
        switch category {
        case "folder":
            colors = [Color(red: 56/255, green: 189/255, blue: 248/255), Color(red: 10/255, green: 132/255, blue: 255/255)]
        case "image":
            colors = [Color(red: 255/255, green: 159/255, blue: 10/255), Color(red: 236/255, green: 72/255, blue: 153/255)]
        case "video":
            colors = [Color(red: 192/255, green: 132/255, blue: 252/255), Color(red: 94/255, green: 92/255, blue: 230/255)]
        case "audio":
            colors = [Color(red: 255/255, green: 107/255, blue: 139/255), Color(red: 225/255, green: 29/255, blue: 72/255)]
        case "pdf":
            colors = [Color(red: 255/255, green: 107/255, blue: 87/255), Color(red: 220/255, green: 38/255, blue: 38/255)]
        case "document":
            colors = [Color(red: 34/255, green: 211/255, blue: 238/255), Color(red: 37/255, green: 99/255, blue: 235/255)]
        case "archive":
            colors = [Color(red: 253/255, green: 224/255, blue: 71/255), Color(red: 249/255, green: 115/255, blue: 22/255)]
        default:
            colors = [Color(red: 52/255, green: 211/255, blue: 153/255), Color(red: 5/255, green: 150/255, blue: 105/255)]
        }
        return LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    static func color(for category: String) -> Color {
        switch category {
        case "folder": return Color(red: 10/255, green: 132/255, blue: 255/255)
        case "image": return .pink
        case "video": return .indigo
        case "audio": return .red
        case "pdf": return Color(red: 220/255, green: 38/255, blue: 38/255)
        case "document": return .blue
        case "archive": return .orange
        default: return .green
        }
    }
}

/// Glossy iOS-style colorful squircle icon tile with subtle top glass sheen.
struct IOSCategoryBadge: View {
    let category: String
    var size: CGFloat = 44

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.27, style: .continuous)
                .fill(FileIconHelper.gradient(for: category))
                .shadow(color: FileIconHelper.color(for: category).opacity(0.28), radius: size * 0.14, y: size * 0.08)

            // Soft top gloss reflection
            VStack {
                RoundedRectangle(cornerRadius: size * 0.25, style: .continuous)
                    .fill(Color.white.opacity(0.22))
                    .frame(height: size * 0.42)
                Spacer()
            }
            .clipShape(RoundedRectangle(cornerRadius: size * 0.27, style: .continuous))

            Image(systemName: FileIconHelper.symbol(for: category))
                .font(.system(size: size * 0.46, weight: .bold))
                .foregroundColor(.white)
        }
        .frame(width: size, height: size)
    }
}

struct DriveFileRow: View {
    let item: DriveItem
    let onMore: () -> Void

    var body: some View {
        HStack(spacing: 14) {
            IOSCategoryBadge(category: item.category, size: 46)

            VStack(alignment: .leading, spacing: 3) {
                Text(item.name)
                    .font(.subheadline.bold())
                    .foregroundColor(.primary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Text(metaText)
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .lineLimit(1)
            }
            Spacer()
            Button(action: onMore) {
                Image(systemName: "ellipsis")
                    .font(.body.weight(.semibold))
                    .foregroundColor(.secondary)
                    .frame(width: 34, height: 34)
                    .background(Color(.secondarySystemBackground))
                    .clipShape(Circle())
            }
            .buttonStyle(.plain)
        }
        .padding(12)
        .background(Color(.systemBackground))
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(Color(.separator).opacity(0.22), lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.04), radius: 8, y: 3)
    }

    private var metaText: String {
        let date = Formatters.relativeDate(epochMs: item.modified)
        if item.isDirectory {
            let count = item.itemCount == 1 ? "1 item" : "\(item.itemCount) items"
            return date.isEmpty ? count : "\(count) • \(date)"
        }
        let size = Formatters.bytes(item.size)
        return date.isEmpty ? size : "\(size) • \(date)"
    }
}

struct DriveFileGridCard: View {
    let item: DriveItem
    let client: DriveAPIClient
    let onMore: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ZStack(alignment: .topTrailing) {
                ZStack {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(Color(.secondarySystemBackground))
                        .frame(height: 104)

                    if !item.isDirectory && (item.category == "image" || item.category == "video") {
                        AsyncImage(url: client.thumbURL(for: item.path)) { phase in
                            if let img = phase.image {
                                img.resizable()
                                    .scaledToFill()
                                    .frame(height: 104)
                                    .clipped()
                                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                            } else {
                                IOSCategoryBadge(category: item.category, size: 52)
                            }
                        }
                    } else {
                        IOSCategoryBadge(category: item.category, size: 54)
                    }
                }

                Button(action: onMore) {
                    Image(systemName: "ellipsis")
                        .font(.caption.bold())
                        .foregroundColor(.primary)
                        .padding(6)
                        .background(.ultraThinMaterial)
                        .clipShape(Circle())
                }
                .padding(6)
                .buttonStyle(.plain)
            }

            HStack(spacing: 6) {
                IOSCategoryBadge(category: item.category, size: 20)
                Text(item.name)
                    .font(.caption.bold())
                    .lineLimit(1)
                    .truncationMode(.middle)
            }

            Text(item.isDirectory ? "\(item.itemCount) items" : Formatters.bytes(item.size))
                .font(.caption2)
                .foregroundColor(.secondary)
        }
        .padding(10)
        .background(Color(.systemBackground))
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .stroke(Color(.separator).opacity(0.22), lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.04), radius: 8, y: 3)
    }
}
