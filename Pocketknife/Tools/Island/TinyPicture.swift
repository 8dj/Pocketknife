import UIKit

/// A live activity may be 4 KB in all. A picture can have half of that, which is enough for an icon.
enum TinyPicture {
    static let limit = 2048

    static func make(from data: Data) -> Data? {
        guard let image = UIImage(data: data), image.size.width > 0, image.size.height > 0 else { return nil }
        for side in [96.0, 72, 56, 40, 28] {
            let small = square(image, side: side)
            for quality in [0.8, 0.6, 0.4, 0.25] {
                if let data = small.jpegData(compressionQuality: quality), data.count <= limit { return data }
            }
        }
        return nil
    }

    private static func square(_ image: UIImage, side: CGFloat) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        format.preferredRange = .standard
        let scale = side / min(image.size.width, image.size.height)
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        return UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format).image { context in
            // Logos are often see-through, and JPEG can't be.
            UIColor.white.setFill()
            context.fill(CGRect(x: 0, y: 0, width: side, height: side))
            image.draw(in: CGRect(x: (side - size.width) / 2, y: (side - size.height) / 2, width: size.width, height: size.height))
        }
    }
}
