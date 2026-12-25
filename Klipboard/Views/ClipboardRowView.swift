import AppKit
import SwiftUI

struct ClipboardRowView: View {
    private static let relativeFormatter: RelativeDateTimeFormatter = {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .abbreviated
        return formatter
    }()

    let item: ClipItem
    /// Passed in so the row redraws when the title changes on the same item.
    let title: String
    let isSelected: Bool
    var shortcutLabel: String? = nil

    var body: some View {
        HStack(spacing: 10) {
            thumbnail
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .lineLimit(1)
                    .font(.system(size: 13))
                HStack(spacing: 4) {
                    if let sourceLabel {
                        Text(sourceLabel)
                            .lineLimit(1)
                    }
                    Text(Self.relativeFormatter.localizedString(for: item.createdAt, relativeTo: Date()))
                }
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
            }
            Spacer()
            if item.isPinned {
                Image(systemName: "pin.fill").foregroundStyle(.secondary)
            }
            if item.isFavorite {
                Image(systemName: "star.fill").foregroundStyle(.yellow)
            }
            ShortcutBadge(label: shortcutLabel)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(isSelected ? Color.accentColor.opacity(0.18) : .clear)
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }

    @ViewBuilder
    private var thumbnail: some View {
        switch item.type {
        case .image:
            ClipThumbnail(item: item) { icon }
        case .color:
            if let text = item.text {
                RoundedRectangle(cornerRadius: 4)
                    .fill(Color(hex: text) ?? .gray)
                    .frame(width: 20, height: 20)
            } else {
                icon
            }
        case .file:
            if let url = item.pasteableFileURLs().first ?? item.fileURL {
                Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
                    .resizable()
                    .frame(width: 24, height: 24)
            } else {
                icon
            }
        default:
            icon
        }
    }

    private var sourceLabel: String? {
        guard item.isWebNote else { return item.sourceApp }
        let title = item.pageTitle?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !title.isEmpty { return title }
        if let host = item.pageURL.flatMap(URL.init(string:))?.host, !host.isEmpty { return host }
        return item.sourceApp
    }

    private var icon: some View {
        Image(systemName: item.isWebNote ? "note.text" : item.type.symbolName)
            .frame(width: 24, height: 24)
            .foregroundStyle(.secondary)
    }
}

extension Color {
    init?(hex: String) {
        var s = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        s.removeAll { $0 == "#" }
        if s.count == 3 {
            s = s.map { "\($0)\($0)" }.joined()
        }
        guard s.count == 6, let value = UInt32(s, radix: 16) else { return nil }
        self.init(
            red: Double((value >> 16) & 0xFF) / 255,
            green: Double((value >> 8) & 0xFF) / 255,
            blue: Double(value & 0xFF) / 255
        )
    }
}
