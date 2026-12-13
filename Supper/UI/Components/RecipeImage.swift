import ImageIO
import SwiftUI
import UIKit

struct RecipeImage: View {
    let data: Data?
    @Environment(\.displayScale) private var scale
    @State private var rendered: (source: Data, image: UIImage)?

    var body: some View {
        GeometryReader { geometry in
            let size = geometry.size
            let request = RecipeImageRequest(data: data, size: size, scale: scale)
            ZStack {
                Rectangle().fill(SupperStyle.subtle)
                if let rendered, rendered.source == data {
                    Image(uiImage: rendered.image)
                        .resizable().scaledToFill()
                        .frame(width: size.width, height: size.height)
                } else if data == nil {
                    Image(systemName: "fork.knife")
                        .font(.title).foregroundStyle(.secondary)
                }
            }
            .task(id: request) {
                guard let data else { rendered = nil; return }
                let image = await RecipeImageDecoder.shared.image(for: request)
                guard !Task.isCancelled else { return }
                rendered = image.map { (data, $0) }
            }
        }
        .clipped()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private struct RecipeImageRequest: Equatable, Sendable {
    let data: Data?
    let pixels: Int

    init(data: Data?, size: CGSize, scale: CGFloat) {
        self.data = data
        let longestSide = max(size.width, size.height) * scale
        // Reuse thumbnails across rows and small layout changes.
        pixels = [256, 512, 768, 1024, 1536].first { CGFloat($0) >= longestSide } ?? 2048
    }
}

private actor RecipeImageDecoder {
    static let shared = RecipeImageDecoder()

    private final class Key: NSObject {
        let request: RecipeImageRequest
        init(_ request: RecipeImageRequest) { self.request = request }
        override var hash: Int { request.data.hashValue ^ request.pixels }
        override func isEqual(_ object: Any?) -> Bool { (object as? Key)?.request == request }
    }

    private let cache = NSCache<Key, UIImage>()
    private init() {
        cache.totalCostLimit = 48 * 1024 * 1024
        cache.countLimit = 80
    }

    func image(for request: RecipeImageRequest) -> UIImage? {
        guard !Task.isCancelled, let data = request.data else { return nil }
        let key = Key(request)
        if let image = cache.object(forKey: key) { return image }
        guard let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary),
              let thumbnail = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceThumbnailMaxPixelSize: request.pixels,
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceShouldCacheImmediately: true
              ] as CFDictionary) else { return nil }
        let image = UIImage(cgImage: thumbnail)
        cache.setObject(image, forKey: key, cost: data.count + thumbnail.bytesPerRow * thumbnail.height)
        return image
    }
}
