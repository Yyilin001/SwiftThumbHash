#if canImport(UIKit)
import CoreGraphics
import Foundation
import UIKit

extension ThumbHash {
    /// Encodes a `UIImage` into a `ThumbHash`, respecting EXIF image orientation
    /// and normalizing pixels to sRGB.
    public init(image: UIImage) throws(ThumbHashError) {
        #if os(watchOS)
        guard let cg = image.cgImage else {
            throw .imageConversionFailed
        }
        try self.init(cgImage: cg)
        #else
        let size = image.size
        guard size.width.isFinite, size.height.isFinite, size.width > 0, size.height > 0 else {
            throw .invalidDimensions(
                width: Self.safeDimensionInt(size.width),
                height: Self.safeDimensionInt(size.height)
            )
        }

        let maxDim = Double(max(size.width, size.height))
        let scale = min(1.0, 100.0 / maxDim)
        let w = max(1, min(100, Int((Double(size.width) * scale).rounded())))
        let h = max(1, min(100, Int((Double(size.height) * scale).rounded())))

        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        var rgba = Data(count: w * h * 4)

        let didDraw: Bool = rgba.withUnsafeMutableBytes { raw in
            guard let baseAddress = raw.baseAddress,
                  let context = CGContext(
                      data: baseAddress,
                      width: w,
                      height: h,
                      bitsPerComponent: 8,
                      bytesPerRow: w * 4,
                      space: colorSpace,
                      bitmapInfo: CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue
                  ) else {
                return false
            }
            // Drawing UIImage via UIKit graphics context properly applies EXIF orientation
            context.concatenate(CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: 0, ty: CGFloat(h)))
            UIGraphicsPushContext(context)
            image.draw(in: CGRect(x: 0, y: 0, width: w, height: h))
            UIGraphicsPopContext()
            return true
        }

        guard didDraw else {
            throw .imageConversionFailed
        }

        Self.unpremultiplyInPlace(&rgba, pixelCount: w * h)
        try self.init(width: w, height: h, rgba: rgba)
        #endif
    }

    /// Decodes this `ThumbHash` into a `UIImage` (~32px on its longest side).
    public func uiImage() throws(ThumbHashError) -> UIImage {
        let cg = try cgImage()
        return UIImage(cgImage: cg)
    }

    /// Decodes this `ThumbHash` off the caller's actor into a `UIImage`.
    public func decodeUIImage() async throws(ThumbHashError) -> UIImage {
        let cg = try await decodeCGImage()
        return UIImage(cgImage: cg)
    }
}

extension ThumbHashColor {
    /// Converts this color to a `UIColor`.
    public var uiColor: UIColor {
        UIColor(
            red: CGFloat(red),
            green: CGFloat(green),
            blue: CGFloat(blue),
            alpha: CGFloat(alpha)
        )
    }
}
#endif
