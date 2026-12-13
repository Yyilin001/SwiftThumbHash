import Foundation

/// A compact, validated binary image placeholder (~21–35 bytes) conforming to
/// Evan Wallace's ThumbHash specification.
///
/// `ThumbHash` validates its binary header and AC payload length at initialization time,
/// making subsequent queries (`averageColor`, `approximateAspectRatio`, `decodeRGBA()`)
/// completely safe and infallible even for untrusted network payloads.
///
/// Encodes and decodes via `Codable` as a single Base64 string for seamless JSON API integration.
public struct ThumbHash: Equatable, Hashable, Sendable, CustomStringConvertible {
    /// The validated raw ThumbHash bytes.
    public let data: Data

    /// Creates a `ThumbHash` from raw bytes, validating header structure and payload length.
    public init(data: Data) throws(ThumbHashError) {
        try ThumbHashCodec.validate(hash: data)
        self.data = (data.startIndex == 0) ? data : Data(data)
    }

    /// Creates a `ThumbHash` by decoding a Base64-encoded string.
    public init(base64Encoded string: String) throws(ThumbHashError) {
        guard let decoded = Data(base64Encoded: string) else {
            throw .invalidBase64String
        }
        try self.init(data: decoded)
    }

    /// Encodes an unpremultiplied RGBA8 pixel buffer (dimensions `1...100`) into a `ThumbHash`.
    public init(width: Int, height: Int, rgba: Data) throws(ThumbHashError) {
        let encoded = try ThumbHashCodec.encode(width: width, height: height, rgba: rgba)
        self.data = encoded
    }

    /// Encodes a `ThumbHashRGBAImage` (dimensions `1...100`) into a `ThumbHash`.
    public init(rgbaImage: ThumbHashRGBAImage) throws(ThumbHashError) {
        try self.init(width: rgbaImage.width, height: rgbaImage.height, rgba: rgbaImage.rgba)
    }

    /// Base64 representation of `data`.
    public var base64EncodedString: String {
        data.base64EncodedString()
    }

    /// Whether the encoded image contains transparency.
    public var hasAlpha: Bool {
        (data[2] & 0x80) != 0
    }

    /// Approximate width-to-height aspect ratio encoded in the hash header.
    public var approximateAspectRatio: Float {
        ThumbHashCodec.approximateAspectRatio(hash: data)
    }

    /// Average unpremultiplied RGBA color encoded in the hash header (useful for instant flat-color placeholders).
    public var averageColor: ThumbHashColor {
        ThumbHashCodec.averageColor(hash: data)
    }

    /// Decodes the hash into an unpremultiplied RGBA8 placeholder image (~32px on its longest side).
    public func decodeRGBA() -> ThumbHashRGBAImage {
        ThumbHashCodec.decode(hash: data)
    }

    public var description: String {
        "ThumbHash(\(data.count) bytes, base64: \(base64EncodedString))"
    }
}

// MARK: - Codable (Single-Value Base64 String)

extension ThumbHash: Codable {
    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        let base64 = try container.decode(String.self)
        do {
            try self.init(base64Encoded: base64)
        } catch {
            throw DecodingError.dataCorruptedError(
                in: container,
                debugDescription: "Invalid ThumbHash payload: \(error)"
            )
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(base64EncodedString)
    }
}
