import ImageIO
import UIKit

struct Screenshot: Identifiable {
    let id = UUID()
    let preview: UIImage
    let jpeg: Data
    let context: String?

    enum ImportError: LocalizedError {
        case unsupported

        var errorDescription: String? {
            "Choose an image that BoardGPT can open as a screenshot."
        }
    }

    static func thumbnail(in data: Data, maxPixels: Int = 2000) throws -> UIImage {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: maxPixels
              ] as CFDictionary) else { throw ImportError.unsupported }
        return UIImage(cgImage: image)
    }

    static func prepare(_ data: Data, context: String? = nil) throws -> Self {
        guard data.count <= 64 * 1024 * 1024 else { throw ImportError.unsupported }
        for size in [2000, 1400, 1000] {
            let image = try thumbnail(in: data, maxPixels: size)
            if let jpeg = image.jpegData(compressionQuality: 0.85), jpeg.count <= 2 * 1024 * 1024 {
                return Self(preview: image, jpeg: jpeg, context: context)
            }
        }
        throw ImportError.unsupported
    }
}
