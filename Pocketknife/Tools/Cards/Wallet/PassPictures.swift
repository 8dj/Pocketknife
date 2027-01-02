import CoreImage.CIFilterBuiltins
import UIKit

/// The picture of a card in the shapes Wallet asks for.
struct PassPictures {
    let files: [String: Data]
    /// What the card looks like from far away.
    let color: PassColor

    init(_ picture: UIImage) {
        let color = Self.color(of: picture)
        self.color = color
        var files: [String: Data] = [:]
        func add(_ name: String, _ width: CGFloat, _ height: CGFloat) {
            let behind = Self.needsMore(picture, width / height) ? Self.blurred(picture) : nil
            for scale in [2, 3] as [CGFloat] {
                files["\(name)@\(Int(scale))x.png"] = Self.draw(picture, over: behind, CGSize(width: width * scale, height: height * scale)).pngData()
            }
        }
        // From iOS 27 on it's the whole card, and before that a strip. The icon is for notifications.
        add("background", 358, 448)
        add("strip", 375, 144)
        for scale in [2, 3] as [CGFloat] {
            files["icon@\(Int(scale))x.png"] = Self.draw(picture, over: nil, CGSize(width: 29 * scale, height: 29 * scale)).pngData()
        }
        self.files = files
    }

    /// Whether filling this shape would cut off too much of the picture.
    private static func needsMore(_ picture: UIImage, _ shape: CGFloat) -> Bool {
        let own = picture.size.width / picture.size.height
        return min(own, shape) / max(own, shape) < 0.75
    }

    /// Fills the shape with the picture. With something behind it, all of the picture stays visible.
    private static func draw(_ picture: UIImage, over behind: UIImage?, _ size: CGSize) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        format.preferredRange = .standard
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            func place(_ picture: UIImage, fills: Bool) {
                let wide = size.width / picture.size.width, tall = size.height / picture.size.height
                let scale = fills ? max(wide, tall) : min(wide, tall)
                let own = CGSize(width: picture.size.width * scale, height: picture.size.height * scale)
                picture.draw(in: CGRect(x: (size.width - own.width) / 2, y: (size.height - own.height) / 2, width: own.width, height: own.height))
            }
            if let behind {
                place(behind, fills: true)
                UIColor.black.withAlphaComponent(0.18).setFill()
                context.fill(CGRect(origin: .zero, size: size), blendMode: .normal)
            }
            place(picture, fills: behind == nil)
        }
    }

    private static func blurred(_ picture: UIImage) -> UIImage? {
        // Blurred pictures don't need many dots.
        guard let small = picture.preparingThumbnail(of: fit(picture.size, in: 240))?.cgImage else { return nil }
        let image = CIImage(cgImage: small)
        let blur = CIFilter.gaussianBlur()
        blur.inputImage = image.clampedToExtent()
        blur.radius = 14
        guard let result = blur.outputImage, let output = CIContext().createCGImage(result, from: image.extent) else { return nil }
        return UIImage(cgImage: output)
    }

    private static func fit(_ size: CGSize, in side: CGFloat) -> CGSize {
        let scale = min(1, side / max(size.width, size.height))
        return CGSize(width: max(1, (size.width * scale).rounded()), height: max(1, (size.height * scale).rounded()))
    }

    /// The average of everything in it.
    private static func color(of picture: UIImage) -> PassColor {
        guard let small = picture.preparingThumbnail(of: fit(picture.size, in: 32))?.cgImage, let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
        else { return PassColor(red: 255, green: 255, blue: 255) }
        context.interpolationQuality = .medium
        context.draw(small, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        guard let dot = context.data?.assumingMemoryBound(to: UInt8.self) else { return PassColor(red: 255, green: 255, blue: 255) }
        return PassColor(red: Int(dot[0]), green: Int(dot[1]), blue: Int(dot[2]))
    }
}
