import Foundation

/// Errors thrown while encoding, validating, or converting a `ThumbHash`.
public enum ThumbHashError: Error, Equatable, Hashable, Sendable {
    /// Image dimensions must be in `1...100` for raw RGBA ThumbHash encoding.
    case invalidDimensions(width: Int, height: Int)
    /// RGBA pixel buffer length does not equal `width * height * 4`.
    case invalidPixelBufferCount(expected: Int, actual: Int)
    /// Hash data is too short for its header or encoded AC coefficient payload.
    case invalidHashData(expectedMinimumBytes: Int, actualBytes: Int)
    /// Header contains a zero aspect-ratio dimension (`lx == 0` or `ly == 0`).
    case invalidAspectRatio
    /// The provided string is not valid Base64 data.
    case invalidBase64String
    /// Platform image decoding or graphics context creation failed.
    case imageConversionFailed
}

/// An unpremultiplied sRGB RGBA color with components in `0...1`.
public struct ThumbHashColor: Equatable, Hashable, Sendable {
    public let red: Float
    public let green: Float
    public let blue: Float
    public let alpha: Float

    public init(red: Float, green: Float, blue: Float, alpha: Float = 1.0) {
        self.red = red
        self.green = green
        self.blue = blue
        self.alpha = alpha
    }
}

/// Raw unpremultiplied RGBA8 pixel buffer produced by decoding a `ThumbHash`
/// or supplied to encode one.
///
/// Pure Foundation type with zero UI framework dependencies, suitable for
/// Apple platforms as well as Linux / Server-Side Swift.
public struct ThumbHashRGBAImage: Equatable, Hashable, Sendable {
    public let width: Int
    public let height: Int
    /// Unpremultiplied 8-bit-per-channel RGBA bytes (`width * height * 4`).
    public let rgba: Data

    public init(width: Int, height: Int, rgba: Data) throws(ThumbHashError) {
        guard width > 0, height > 0 else {
            throw .invalidDimensions(width: width, height: height)
        }
        let (pixelCount, overflow1) = width.multipliedReportingOverflow(by: height)
        let (expected, overflow2) = pixelCount.multipliedReportingOverflow(by: 4)
        guard !overflow1, !overflow2 else {
            throw .invalidDimensions(width: width, height: height)
        }
        guard rgba.count == expected else {
            throw .invalidPixelBufferCount(expected: expected, actual: rgba.count)
        }
        self.width = width
        self.height = height
        self.rgba = rgba
    }

    internal init(validatedWidth width: Int, height: Int, rgba: Data) {
        self.width = width
        self.height = height
        self.rgba = rgba
    }

    /// Returns a copy of `rgba` converted from unpremultiplied alpha to premultiplied alpha
    /// (matching CoreGraphics / UIKit / AppKit bitmap expectations).
    public func premultipliedRGBA() -> Data {
        var result = rgba
        result.withUnsafeMutableBytes { rawBuffer in
            guard let ptr = rawBuffer.bindMemory(to: UInt8.self).baseAddress else { return }
            let pixelCount = width * height
            var offset = 0
            for _ in 0..<pixelCount {
                let a = UInt16(ptr[offset + 3])
                if a < 255 {
                    ptr[offset + 0] = UInt8(min(255, (UInt16(ptr[offset + 0]) * a) / 255))
                    ptr[offset + 1] = UInt8(min(255, (UInt16(ptr[offset + 1]) * a) / 255))
                    ptr[offset + 2] = UInt8(min(255, (UInt16(ptr[offset + 2]) * a) / 255))
                }
                offset += 4
            }
        }
        return result
    }
}
