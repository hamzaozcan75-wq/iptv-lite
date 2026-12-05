import UIKit
import ImageIO

/// Loads channel/film logos as small thumbnails.
///
/// IPTV providers often serve very large logo files. Decoding and keeping the
/// full-resolution image for a 46pt table cell was enough to push the 1st-gen
/// iPad Air (1 GB RAM) over its Jetsam limit. Every image is therefore
/// downsampled before it is cached, and the cache is bounded by real bytes.
final class ImageLoader {
    static let shared = ImageLoader()

    private let cache = NSCache<NSString, UIImage>()
    private let session: URLSession
    private let maxPixelSize: CGFloat = 128

    private init() {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 20
        config.timeoutIntervalForResource = 40
        config.requestCachePolicy = .returnCacheDataElseLoad
        config.httpMaximumConnectionsPerHost = 2
        config.urlCache = URLCache(memoryCapacity: 2 * 1024 * 1024,
                                   diskCapacity: 24 * 1024 * 1024,
                                   diskPath: "IPTVLiteImages")
        session = URLSession(configuration: config)

        cache.countLimit = 200
        // ~16 MB of decoded thumbnails is plenty for the visible cells.
        cache.totalCostLimit = 16 * 1024 * 1024
    }

    func load(_ urlString: String?, completion: @escaping (UIImage?) -> Void) {
        guard let value = urlString?.trimmingCharacters(in: .whitespacesAndNewlines),
              !value.isEmpty, let url = URL(string: value) else {
            completion(nil)
            return
        }
        let key = value as NSString
        if let image = cache.object(forKey: key) {
            completion(image)
            return
        }

        let task = session.dataTask(with: url) { [weak self] data, _, _ in
            guard let self = self else { return }
            let image = data.flatMap { self.downsample($0) }
            if let image = image {
                self.cache.setObject(image, forKey: key, cost: self.cost(of: image))
            }
            DispatchQueue.main.async { completion(image) }
        }
        task.resume()
    }

    func clear() {
        cache.removeAllObjects()
        session.configuration.urlCache?.removeAllCachedResponses()
    }

    /// Decodes only a thumbnail instead of the full image, which keeps the
    /// memory cost of even a 4K logo at roughly 64 KB.
    private func downsample(_ data: Data) -> UIImage? {
        let sourceOptions: [CFString: Any] = [kCGImageSourceShouldCache: false]
        guard let source = CGImageSourceCreateWithData(data as CFData,
                                                       sourceOptions as CFDictionary) else {
            return nil
        }
        // Refuse decompression bombs. Even a downsample has to decode the
        // source once, and a single absurdly large logo can exhaust the iPad.
        if let rawProperties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil),
           let properties = rawProperties as? [CFString: Any],
           let width = (properties[kCGImagePropertyPixelWidth] as? NSNumber)?.intValue,
           let height = (properties[kCGImagePropertyPixelHeight] as? NSNumber)?.intValue,
           width > 0, height > 0,
           width * height > 24_000_000 {
            return nil
        }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: Int(maxPixelSize)
        ]
        // Never fall back to the full-size image here: that is exactly what
        // exhausted memory before.
        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            return nil
        }
        return UIImage(cgImage: cgImage)
    }

    private func cost(of image: UIImage) -> Int {
        guard let cgImage = image.cgImage else { return 1 }
        return cgImage.bytesPerRow * cgImage.height
    }
}
