import AppKit
import ImageIO
import SwiftUI
import TallowCore
import UniformTypeIdentifiers

/// A round photo, or initials on one of Tallow's pastels.
struct Avatar: View {
    let id: UUID?
    let name: String
    let photo: Data?
    var size: CGFloat = 32

    var body: some View {
        Group {
            if let image = photo.flatMap(Photos.image) {
                Image(decorative: image, scale: 1).resizable().interpolation(.high).scaledToFill()
            } else {
                let colors = SubjectColor.allCases
                colors[Int(id?.uuid.15 ?? 0) % colors.count].fill
                    .overlay { Text(verbatim: initials).font(.system(size: size * 0.38, weight: .medium)).foregroundStyle(Theme.ink) }
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .accessibilityHidden(true)
    }

    private var initials: String {
        let words = name.split(separator: " ")
        return (words.count > 1 ? [words.first, words.last] : [words.first]).compactMap { $0?.first.map(String.init) }.joined().uppercased()
    }
}

@MainActor enum Photos {
    private static let side = 256
    private static let cache = NSCache<NSData, CGImage>()
    /// Asks for an image file. Replaced by the self-check.
    static var choose: @MainActor () async -> URL? = {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.message = "Choose a photo for your profile"
        panel.prompt = "Choose"
        guard let window = NSApp.keyWindow else { return panel.runModal() == .OK ? panel.url : nil }
        return await panel.beginSheetModal(for: window) == .OK ? panel.url : nil
    }

    /// For showing. Friends' photos come from their apps, so an oversized one is refused before it is decoded.
    static func image(_ data: Data) -> CGImage? {
        if let known = cache.object(forKey: data as NSData) { return known }
        guard let source = CGImageSourceCreateWithData(data as CFData, nil), let size = pixels(source), max(size.width, size.height) <= 1024,
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return nil }
        cache.setObject(image, forKey: data as NSData)
        return image
    }

    /// The middle of a picture as a small square JPEG. Drawing it afresh leaves out its location and other details.
    static func prepare(_ url: URL) -> Data? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil), let size = pixels(source), min(size.width, size.height) > 0 else { return nil }
        let long = max(size.width, size.height) / min(size.width, size.height) * CGFloat(side)
        let options = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
                       kCGImageSourceThumbnailMaxPixelSize: min(4096, long.rounded(.up))] as CFDictionary
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options),
              let canvas = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                     bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        let full = CGFloat(side), scale = full / CGFloat(min(image.width, image.height))
        let w = CGFloat(image.width) * scale, h = CGFloat(image.height) * scale
        canvas.setFillColor(.white)
        canvas.fill(CGRect(x: 0, y: 0, width: full, height: full))
        canvas.interpolationQuality = .high
        canvas.draw(image, in: CGRect(x: (full - w) / 2, y: (full - h) / 2, width: w, height: h))
        guard let square = canvas.makeImage() else { return nil }
        // The server takes 45,000 bytes at most.
        return [0.85, 0.7, 0.5, 0.3, 0.1].lazy.compactMap { jpeg(square, $0) }.first { $0.count <= 44_000 }
    }

    private static func jpeg(_ image: CGImage, _ quality: Double) -> Data? {
        let data = NSMutableData()
        guard let out = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(out, image, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
        return CGImageDestinationFinalize(out) ? data as Data : nil
    }

    private static func pixels(_ source: CGImageSource) -> CGSize? {
        guard let p = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let w = p[kCGImagePropertyPixelWidth] as? CGFloat, let h = p[kCGImagePropertyPixelHeight] as? CGFloat else { return nil }
        return CGSize(width: w, height: h)
    }
}
