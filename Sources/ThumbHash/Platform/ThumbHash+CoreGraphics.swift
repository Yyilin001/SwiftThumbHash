#if canImport(CoreGraphics)
import CoreGraphics
import Foundation

extension ThumbHash {
    /// Encodes a `CGImage` into a `ThumbHash`, automatically downsampling to at most `100×100`
    /// in sRGB color space so Display P3, grayscale, and CMYK inputs encode accurately.
    public init(cgImage: CGImage) throws(ThumbHashError) {
        let srcW = cgImage.width
        let srcH = cgImage.height
        guard srcW > 0, srcH > 0 else {
            throw .invalidDimensions(width: srcW, height: srcH)
        }

        let maxDim = Double(max(srcW, srcH))
        let scale = min(1.0, 100.0 / maxDim)
        let w = max(1, min(100, Int((Double(srcW) * scale).rounded())))
        let h = max(1, min(100, Int((Double(srcH) * scale).rounded())))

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
            context.interpolationQuality = .medium
            context.draw(cgImage, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }

        guard didDraw else {
            throw .imageConversionFailed
        }

        Self.unpremultiplyInPlace(&rgba, pixelCount: w * h)
        try self.init(width: w, height: h, rgba: rgba)
    }

    /// Decodes this `ThumbHash` into a `CGImage` (~32px on its longest side, premultiplied sRGB RGBA).
    public func cgImage() throws(ThumbHashError) -> CGImage {
        let decoded = decodeRGBA()
        let premultiplied = decoded.premultipliedRGBA()
        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGBitmapInfo(
            rawValue: CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue
        )

        guard let provider = CGDataProvider(data: premultiplied as CFData),
              let image = CGImage(
                  width: decoded.width,
                  height: decoded.height,
                  bitsPerComponent: 8,
                  bitsPerPixel: 32,
                  bytesPerRow: decoded.width * 4,
                  space: colorSpace,
                  bitmapInfo: bitmapInfo,
                  provider: provider,
                  decode: nil,
                  shouldInterpolate: true,
                  intent: .perceptual
              ) else {
            throw .imageConversionFailed
        }

        return image
    }

    /// Decodes this `ThumbHash` off the caller's actor into a `CGImage`.
    public func decodeCGImage() async throws(ThumbHashError) -> CGImage {
        let hash = self
        let task = Task.detached(priority: .userInitiated) { () -> Result<CGImage, ThumbHashError> in
            do throws(ThumbHashError) {
                return .success(try hash.cgImage())
            } catch {
                return .failure(error)
            }
        }
        return try await task.value.get()
    }

    internal static func safeDimensionInt(_ value: CGFloat) -> Int {
        guard value.isFinite else { return 0 }
        let d = Double(value)
        if d >= Double(Int.max) { return Int.max }
        if d <= Double(Int.min) { return Int.min }
        return Int(d)
    }

    internal static func unpremultiplyInPlace(_ rgba: inout Data, pixelCount: Int) {
        rgba.withUnsafeMutableBytes { raw in
            guard let ptr = raw.bindMemory(to: UInt8.self).baseAddress else { return }
            var offset = 0
            for _ in 0..<pixelCount {
                let a = UInt16(ptr[offset + 3])
                if a > 0 && a < 255 {
                    ptr[offset + 0] = UInt8(min(255, (UInt16(ptr[offset + 0]) * 255) / a))
                    ptr[offset + 1] = UInt8(min(255, (UInt16(ptr[offset + 1]) * 255) / a))
                    ptr[offset + 2] = UInt8(min(255, (UInt16(ptr[offset + 2]) * 255) / a))
                }
                offset += 4
            }
        }
    }
}
#endif
