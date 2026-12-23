import AppKit
import ImageIO
import SwiftUI

/// Small image shown in a list row; `placeholder` fills in until it has loaded.
struct ClipThumbnail<Placeholder: View>: View {
    let item: ClipItem
    @ViewBuilder let placeholder: Placeholder
    @State private var loaded: NSImage?

    var body: some View {
        Group {
            if let image = loaded ?? ClipImageLoader.cachedThumbnail(for: item) {
                Image(nsImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .frame(width: 32, height: 32)
                    .clipShape(RoundedRectangle(cornerRadius: 4))
            } else {
                placeholder
            }
        }
        .task { loaded = await ClipImageLoader.thumbnail(for: item) }
    }
}

/// Large image shown in the preview pane, with its original size.
struct ClipImagePreview<Missing: View>: View {
    let item: ClipItem
    @ViewBuilder let missing: Missing
    @State private var loaded: ClipImageLoader.LoadedImage?
    @State private var hasFailed = false

    var body: some View {
        Group {
            if let loaded {
                Image(nsImage: loaded.image)
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                Text("\(loaded.pixelWidth) × \(loaded.pixelHeight) px")
                    .font(.caption).foregroundStyle(.secondary)
            } else if hasFailed {
                missing
            } else {
                Color.clear
            }
        }
        .task {
            // Larger than the pane on a Retina screen, smaller than a full screenshot in memory.
            loaded = await ClipImageLoader.load(item, maxPixels: 1600)
            hasFailed = loaded == nil
        }
    }
}

/// Decodes history images scaled down and off the main thread. A full-size screenshot
/// takes about 0.1 s, which would stall the list and preview.
enum ClipImageLoader {
    struct LoadedImage {
        let image: NSImage
        let pixelWidth: Int
        let pixelHeight: Int
    }

    private static let thumbnails: NSCache<NSUUID, NSImage> = {
        let cache = NSCache<NSUUID, NSImage>()
        cache.countLimit = 100
        cache.totalCostLimit = 5 * 1024 * 1024
        return cache
    }()

    static func cachedThumbnail(for item: ClipItem) -> NSImage? {
        thumbnails.object(forKey: item.id as NSUUID)
    }

    static func thumbnail(for item: ClipItem) async -> NSImage? {
        if let cached = cachedThumbnail(for: item) { return cached }
        guard let image = await load(item, maxPixels: 64)?.image else { return nil }
        thumbnails.setObject(image, forKey: item.id as NSUUID, cost: 64 * 64 * 4)
        return image
    }

    static func load(_ item: ClipItem, maxPixels: Int) async -> LoadedImage? {
        await Task.detached(priority: .userInitiated) {
            item.payload.flatMap { decode($0, maxPixels: maxPixels) }
        }.value
    }

    static func decode(_ data: Data, maxPixels: Int) -> LoadedImage? {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixels,
        ]
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        else { return nil }
        return LoadedImage(
            image: NSImage(cgImage: image, size: NSSize(width: image.width, height: image.height)),
            pixelWidth: properties[kCGImagePropertyPixelWidth] as? Int ?? image.width,
            pixelHeight: properties[kCGImagePropertyPixelHeight] as? Int ?? image.height
        )
    }
}
