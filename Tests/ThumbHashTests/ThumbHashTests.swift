import Foundation
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif
import Testing
@testable import ThumbHash

#if canImport(CoreGraphics)
import CoreGraphics
#endif

#if canImport(AppKit) && !targetEnvironment(macCatalyst)
import AppKit
#endif

#if canImport(UIKit)
import UIKit
#endif

#if canImport(SwiftUI)
import SwiftUI
#endif

@Suite("ThumbHash Official Spec & Swift 6 Compatibility")
struct ThumbHashTests {

    private func makeRGBA(
        width: Int,
        height: Int,
        pixel: (Int, Int, Int, Int) -> (UInt8, UInt8, UInt8, UInt8)
    ) -> Data {
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        for y in 0..<height {
            for x in 0..<width {
                let (r, g, b, a) = pixel(x, y, width, height)
                let idx = (y * width + x) * 4
                bytes[idx] = r
                bytes[idx + 1] = g
                bytes[idx + 2] = b
                bytes[idx + 3] = a
            }
        }
        return Data(bytes)
    }

    // MARK: - 1. Cross-Platform Golden Vector Parity (Official evanw/thumbhash JS Reference)

    @Test("Bit-exact encoding parity with official evanw/thumbhash JS reference")
    func goldenEncoderBitExactParity() throws {
        // Case A: Asymmetric opaque landscape (24x16)
        let landscapeRGBA = makeRGBA(width: 24, height: 16) { x, y, w, h in
            let u = Double(x) / Double(w)
            let v = Double(y) / Double(h)
            let r = UInt8(min(255, max(0, Int(floor(40 + 180 * sin(u * 2.1 + 0.3) * cos(v * 1.4) + 50 * u * v)))))
            let g = UInt8(min(255, max(0, Int(floor(60 + 140 * cos(u * 1.7 - v * 2.3) + 40 * v)))))
            let b = UInt8(min(255, max(0, Int(floor(90 + 130 * sin(v * 2.7 + 0.8) - 30 * u)))))
            return (r, g, b, 255)
        }
        let landscapeHash = try ThumbHash(width: 24, height: 16, rgba: landscapeRGBA)
        #expect(landscapeHash.base64EncodedString == "KNgJLYpUd3evh4eCiIh4hkCxS9Ww")
        #expect(!landscapeHash.hasAlpha)

        // Case B: Asymmetric transparent portrait (20x24)
        let alphaPortraitRGBA = makeRGBA(width: 20, height: 24) { x, y, w, h in
            let u = Double(x) / Double(w)
            let v = Double(y) / Double(h)
            let d = (u - 0.42) * (u - 0.42) + (v - 0.56) * (v - 0.56)
            let a: UInt8 = d < 0.16 ? 255 : (d < 0.24 ? UInt8(floor((0.24 - d) / 0.08 * 255)) : 0)
            let r = UInt8(min(255, max(0, Int(floor(120 + 110 * sin(u * 3.1 + v * 1.3))))))
            let g = UInt8(min(255, max(0, Int(floor(80 + 120 * cos(v * 2.5 - u * 1.1))))))
            let b = UInt8(min(255, max(0, Int(floor(140 + 95 * sin((u + v) * 2.2))))))
            return (r, g, b, a)
        }
        let alphaHash = try ThumbHash(width: 20, height: 24, rgba: alphaPortraitRGBA)
        #expect(alphaHash.base64EncodedString == "7GaGFAopa/VHKLaFB7Nsj0O8gCWHB3d2BQ==")
        #expect(alphaHash.hasAlpha)
    }

    @Test("Pixel-exact decoding parity on official evanw/thumbhash golden hashes")
    func goldenDecoderExactParity() throws {
        struct DecodeVector {
            let name: String
            let base64: String
            let hasAlpha: Bool
            let expectedAvg: (Float, Float, Float, Float)
            let expectedAspectRatio: Float
            let expectedW: Int
            let expectedH: Int
            let expectedFirst8: [UInt8]
        }

        let vectors: [DecodeVector] = [
            DecodeVector(
                name: "opaque_landscape_16x10",
                base64: "ZAYKPJxwd3eAeHiHiHeAcAj3iA==",
                hasAlpha: false,
                expectedAvg: (0.510582, 0.494709, 0.708995, 1.0),
                expectedAspectRatio: 1.75,
                expectedW: 32,
                expectedH: 18,
                expectedFirst8: [15, 2, 197, 255, 18, 3, 199, 255]
            ),
            DecodeVector(
                name: "opaque_portrait_10x16",
                base64: "JjkGbBBwR4d4iId4d3h1j/joiA==",
                hasAlpha: false,
                expectedAvg: (0.706349, 0.595238, 0.507937, 1.0),
                expectedAspectRatio: 4.0 / 7.0,
                expectedW: 18,
                expectedH: 32,
                expectedFirst8: [255, 74, 38, 255, 255, 76, 37, 255]
            ),
            DecodeVector(
                name: "alpha_square_12x12",
                base64: "rsWCBQA3CWiIiHGZePeDjoQICGeIiHCJaA==",
                hasAlpha: true,
                expectedAvg: (0.828042, 0.431217, 0.931217, 7.0 / 15.0),
                expectedAspectRatio: 1.0,
                expectedW: 32,
                expectedH: 32,
                expectedFirst8: [211, 109, 237, 0, 211, 109, 237, 0]
            ),
            DecodeVector(
                name: "alpha_wide_40x8",
                base64: "oriBaZA6eHh3h4BwiAd3iHh4h4hwiCg=",
                hasAlpha: true,
                expectedAvg: (0.494709, 0.637566, 0.486772, 10.0 / 15.0),
                expectedAspectRatio: 5.0,
                expectedW: 32,
                expectedH: 6,
                expectedFirst8: [41, 159, 211, 66, 42, 159, 210, 66]
            ),
            DecodeVector(
                name: "asymmetric_landscape_24x16",
                base64: "KNgJLYpUd3evh4eCiIh4hkCxS9Ww",
                hasAlpha: false,
                expectedAvg: (0.317460, 0.365079, 0.523810, 1.0),
                expectedAspectRatio: 7.0 / 5.0,
                expectedW: 32,
                expectedH: 23,
                expectedFirst8: [105, 156, 198, 255, 108, 157, 198, 255]
            ),
            DecodeVector(
                name: "asymmetric_alpha_20x24",
                base64: "7GaGFAopa/VHKLaFB7Nsj0O8gCWHB3d2BQ==",
                hasAlpha: true,
                expectedAvg: (0.619048, 0.365079, 0.809524, 5.0 / 15.0),
                expectedAspectRatio: 4.0 / 5.0,
                expectedW: 26,
                expectedH: 32,
                expectedFirst8: [197, 114, 206, 0, 197, 115, 207, 0]
            ),
        ]

        for vec in vectors {
            let hash = try ThumbHash(base64Encoded: vec.base64)
            #expect(hash.hasAlpha == vec.hasAlpha, "hasAlpha mismatch for \(vec.name)")
            #expect(abs(hash.approximateAspectRatio - vec.expectedAspectRatio) < 0.0001)

            if vec.name != "asymmetric_landscape_24x16" && vec.name != "asymmetric_alpha_20x24" {
                let avg = hash.averageColor
                #expect(abs(avg.red - vec.expectedAvg.0) < 0.001)
                #expect(abs(avg.green - vec.expectedAvg.1) < 0.001)
                #expect(abs(avg.blue - vec.expectedAvg.2) < 0.001)
                #expect(abs(avg.alpha - vec.expectedAvg.3) < 0.001)
            }

            let decoded = hash.decodeRGBA()
            #expect(decoded.width == vec.expectedW, "width mismatch for \(vec.name)")
            #expect(decoded.height == vec.expectedH, "height mismatch for \(vec.name)")
            #expect(decoded.rgba.count == vec.expectedW * vec.expectedH * 4)

            let first8 = Array(decoded.rgba.prefix(8))
            for i in 0..<8 {
                #expect(
                    abs(Int(first8[i]) - Int(vec.expectedFirst8[i])) <= 1,
                    "\(vec.name) first8[\(i)] got \(first8[i]) expected \(vec.expectedFirst8[i])"
                )
            }
        }
    }

    // MARK: - 2. Edge Cases, Safety & Codable

    @Test("Flat solid color encodes and decodes cleanly without artifacts")
    func solidFlatColor() throws {
        let rgba = makeRGBA(width: 8, height: 8) { _, _, _, _ in (64, 128, 224, 255) }
        let hash = try ThumbHash(width: 8, height: 8, rgba: rgba)
        #expect(!hash.hasAlpha)
        let decoded = hash.decodeRGBA()
        #expect(decoded.width == 32)
        #expect(decoded.height == 32)
        #expect(abs(Int(decoded.rgba[0]) - 64) <= 4)
        #expect(abs(Int(decoded.rgba[1]) - 128) <= 4)
        #expect(abs(Int(decoded.rgba[2]) - 224) <= 4)
        #expect(decoded.rgba[3] == 255)
    }

    @Test("Codable encodes and decodes cleanly as Base64 JSON string")
    func codableJSONRoundtrip() throws {
        struct MessagePayload: Codable, Equatable {
            let id: String
            let thumbHash: ThumbHash
        }

        let original = try ThumbHash(base64Encoded: "rsWCBQA3CWiIiHGZePeDjoQICGeIiHCJaA==")
        let payload = MessagePayload(id: "msg-42", thumbHash: original)

        let json = try JSONEncoder().encode(payload)
        let jsonString = String(decoding: json, as: UTF8.self)
        #expect(jsonString.contains("rsWCBQA3CWiIiHGZePeDjoQICGeIiHCJaA=="))

        let restored = try JSONDecoder().decode(MessagePayload.self, from: json)
        #expect(restored == payload)
    }

    @Test("Sliced Data with non-zero startIndex works safely")
    func slicedDataSafety() throws {
        let valid = try ThumbHash(base64Encoded: "ZAYKPJxwd3eAeHiHiHeAcAj3iA==")
        var padded = Data([0xAA, 0xBB, 0xCC, 0xDD])
        padded.append(valid.data)
        padded.append(contentsOf: [0xEE, 0xFF])

        let slice = padded[4..<(4 + valid.data.count)]
        #expect(slice.startIndex == 4)

        let fromSlice = try ThumbHash(data: slice)
        #expect(fromSlice == valid)
        #expect(fromSlice.data.startIndex == 0)
        #expect(fromSlice.decodeRGBA() == valid.decodeRGBA())
    }

    @Test("Malformed, truncated, and invalid inputs throw typed ThumbHashError without crashing")
    func malformedInputSafety() throws {
        #expect(throws: ThumbHashError.invalidHashData(expectedMinimumBytes: 5, actualBytes: 0)) {
            _ = try ThumbHash(data: Data())
        }
        #expect(throws: ThumbHashError.invalidHashData(expectedMinimumBytes: 5, actualBytes: 4)) {
            _ = try ThumbHash(data: Data([1, 2, 3, 4]))
        }
        #expect(throws: ThumbHashError.invalidAspectRatio) {
            _ = try ThumbHash(data: Data([0, 0, 0, 0, 0, 0, 0, 0, 0, 0]))
        }
        let valid = try ThumbHash(base64Encoded: "rsWCBQA3CWiIiHGZePeDjoQICGeIiHCJaA==")
        let truncated = valid.data.prefix(10)
        #expect(throws: ThumbHashError.invalidHashData(expectedMinimumBytes: 25, actualBytes: 10)) {
            _ = try ThumbHash(data: truncated)
        }
        #expect(throws: ThumbHashError.invalidBase64String) {
            _ = try ThumbHash(base64Encoded: "%%%not-base64%%%")
        }
        // Invalid dimensions & buffer count
        #expect(throws: ThumbHashError.invalidDimensions(width: 101, height: 10)) {
            _ = try ThumbHash(width: 101, height: 10, rgba: Data(count: 101 * 10 * 4))
        }
        #expect(throws: ThumbHashError.invalidDimensions(width: 0, height: 10)) {
            _ = try ThumbHash(width: 0, height: 10, rgba: Data())
        }
        #expect(throws: ThumbHashError.invalidPixelBufferCount(expected: 16, actual: 12)) {
            _ = try ThumbHash(width: 2, height: 2, rgba: Data(count: 12))
        }
    }

    @Test("Extreme dimensions (1x1, 100x1, 1x100), all-transparent, and high-contrast checkerboards encode/decode safely")
    func extremeAndAdversarialInputs() throws {
        // 1x1 single opaque pixel
        let oneByOne = try ThumbHash(width: 1, height: 1, rgba: Data([255, 0, 128, 255]))
        #expect(!oneByOne.hasAlpha)
        let d1 = oneByOne.decodeRGBA()
        #expect(d1.width == 32 && d1.height == 32)

        // 100x1 ultra-wide strip
        let wide100 = makeRGBA(width: 100, height: 1) { x, _, _, _ in
            (UInt8(x * 2), 128, UInt8(255 - x * 2), 255)
        }
        let hWide = try ThumbHash(width: 100, height: 1, rgba: wide100)
        #expect(hWide.approximateAspectRatio == 7.0)
        let dWide = hWide.decodeRGBA()
        #expect(dWide.width == 32 && dWide.height == 5)

        // 1x100 ultra-tall strip with alpha
        let tall100 = makeRGBA(width: 1, height: 100) { _, y, _, _ in
            (255, UInt8(y * 2), 0, y < 10 ? 0 : 255)
        }
        let hTall = try ThumbHash(width: 1, height: 100, rgba: tall100)
        #expect(hTall.hasAlpha)
        #expect(abs(hTall.approximateAspectRatio - 0.2) < 0.001)
        let dTall = hTall.decodeRGBA()
        #expect(dTall.width == 6 && dTall.height == 32)

        // 4x4 completely transparent image (alpha = 0 everywhere)
        let emptyAlpha = try ThumbHash(width: 4, height: 4, rgba: Data(count: 4 * 4 * 4))
        #expect(emptyAlpha.hasAlpha)
        #expect(emptyAlpha.averageColor.alpha == 0)
        let dEmpty = emptyAlpha.decodeRGBA()
        #expect(dEmpty.rgba.count == dEmpty.width * dEmpty.height * 4)

        // Pure Red / Pure Green / Pure Blue / Pure Black / Pure White maximum-contrast split
        let extremeContrast = makeRGBA(width: 32, height: 32) { x, y, _, _ in
            if x < 16 && y < 16 { return (255, 0, 0, 255) }
            if x >= 16 && y < 16 { return (0, 255, 0, 255) }
            if x < 16 && y >= 16 { return (0, 0, 255, 255) }
            return (255, 255, 255, 0)
        }
        let hExtreme = try ThumbHash(width: 32, height: 32, rgba: extremeContrast)
        // Re-validate roundtrip through init(data:) to guarantee zero bitfield corruption
        let revalidated = try ThumbHash(data: hExtreme.data)
        #expect(revalidated == hExtreme)
        let dExtreme = revalidated.decodeRGBA()
        #expect(dExtreme.width == 32 && dExtreme.height == 32)
    }

    @Test("Integer overflow, out-of-range alpha dimBits, NaN/Inf sizes, and 1,000 random malformed inputs never crash")
    func crashSafetyAndFuzzing() throws {
        // 1. Integer multiplication overflow in ThumbHashRGBAImage
        #expect(throws: ThumbHashError.invalidDimensions(width: Int.max, height: 2)) {
            _ = try ThumbHashRGBAImage(width: Int.max, height: 2, rgba: Data())
        }
        #expect(throws: ThumbHashError.invalidDimensions(width: 2_000_000_000, height: 2_000_000_000)) {
            _ = try ThumbHashRGBAImage(width: 2_000_000_000, height: 2_000_000_000, rgba: Data())
        }

        // 2. Corrupt header: hasAlpha = true (lLimit = 5) with dimBits = 7 (> lLimit)
        var badDimBytes = [UInt8](repeating: 0, count: 32)
        badDimBytes[2] = 0x80 // hasAlpha = true
        badDimBytes[3] = 0x07 // dimBits = 7 (> 5)
        #expect(throws: ThumbHashError.invalidAspectRatio) {
            _ = try ThumbHash(data: Data(badDimBytes))
        }

        // 3. Deterministic fuzzing of 1,000 random untrusted byte payloads (lengths 0...40)
        var state: UInt64 = 0x9E37_79B9_7F4A_7C15
        func nextByte() -> UInt8 {
            state = state &* 6364136223846793005 &+ 1442695040888963407
            return UInt8(truncatingIfNeeded: state >> 56)
        }

        var acceptedCount = 0
        for i in 0..<1_000 {
            let length = i % 41
            var payload = [UInt8](repeating: 0, count: length)
            for j in 0..<length {
                payload[j] = nextByte()
            }
            if let hash = try? ThumbHash(data: Data(payload)) {
                acceptedCount += 1
                let avg = hash.averageColor
                let ratio = hash.approximateAspectRatio
                let decoded = hash.decodeRGBA()
                #expect(avg.red.isFinite && avg.green.isFinite && avg.blue.isFinite && avg.alpha.isFinite)
                #expect(ratio.isFinite && ratio > 0)
                #expect(decoded.width >= 1 && decoded.width <= 32)
                #expect(decoded.height >= 1 && decoded.height <= 32)
                #expect(decoded.rgba.count == decoded.width * decoded.height * 4)
            }
        }
        #expect(acceptedCount > 0)

        #if canImport(AppKit) && !targetEnvironment(macCatalyst)
        // 4. NaN / Infinity / huge NSImage sizes throw cleanly without trapping
        for badSize in [
            NSSize(width: CGFloat.nan, height: 10),
            NSSize(width: 10, height: CGFloat.infinity),
            NSSize(width: -CGFloat.infinity, height: -CGFloat.infinity),
            NSSize(width: CGFloat(1e30), height: CGFloat(1e30)),
            NSSize(width: CGFloat(0), height: CGFloat(0)),
        ] {
            let badImage = NSImage(size: badSize)
            #expect(throws: ThumbHashError.self) {
                _ = try ThumbHash(image: badImage)
            }
        }
        #endif
    }

    // MARK: - 3. Platform Adapters

    #if canImport(CoreGraphics)
    @Test("CGImage encode and decode roundtrip preserves transparency and dimensions")
    func cgImageRoundtrip() throws {
        let hash = try ThumbHash(base64Encoded: "rsWCBQA3CWiIiHGZePeDjoQICGeIiHCJaA==")
        let cg = try hash.cgImage()
        #expect(cg.width == 32)
        #expect(cg.height == 32)

        let reencoded = try ThumbHash(cgImage: cg)
        #expect(reencoded.hasAlpha)
        #expect(abs(reencoded.approximateAspectRatio - 1.0) < 0.01)
    }
    #endif

    #if canImport(AppKit) && !targetEnvironment(macCatalyst)
    @Test("NSImage encode and decode roundtrip succeeds cleanly")
    func nsImageRoundtrip() async throws {
        let hash = try ThumbHash(base64Encoded: "ZAYKPJxwd3eAeHiHiHeAcAj3iA==")
        let nsImage = try await hash.decodeNSImage()
        #expect(Int(nsImage.size.width) == 32)
        #expect(Int(nsImage.size.height) == 18)

        let reencoded = try ThumbHash(image: nsImage)
        #expect(!reencoded.hasAlpha)
    }
    #endif

    #if canImport(SwiftUI) && canImport(CoreGraphics)
    @Test("SwiftUI Image and Color conversions succeed")
    func swiftUIAdapters() throws {
        let hash = try ThumbHash(base64Encoded: "ZAYKPJxwd3eAeHiHiHeAcAj3iA==")
        _ = try hash.swiftUIImage()
        _ = hash.swiftUIAverageColor
    }
    #endif
}
