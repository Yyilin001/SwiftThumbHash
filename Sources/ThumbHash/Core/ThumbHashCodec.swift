import Foundation
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#elseif canImport(ucrt)
import ucrt
#endif

/// Internal bit-exact implementation of Evan Wallace's ThumbHash specification.
///
/// Optimized for modern Swift 6:
/// - Stack-allocated temporary buffers (`withUnsafeTemporaryAllocation`) eliminate per-call heap churn.
/// - Precomputed 1D cosine lookup tables reduce transcendental `cos()` evaluations by ~30x on decode.
/// - Safe against sliced `Data` (`startIndex != 0`) and malformed/truncated network payloads.
enum ThumbHashCodec {
    // MARK: - Validation

    /// Validates header layout, non-zero aspect ratio dimensions, and exact minimum AC byte count.
    static func validate(hash: Data) throws(ThumbHashError) {
        let count = hash.count
        guard count >= 5 else {
            throw .invalidHashData(expectedMinimumBytes: 5, actualBytes: count)
        }

        let headerInfo: (lx: Int, ly: Int, rawAspectDim: Int, lLimit: Int, hasAlpha: Bool) = hash.withUnsafeBytes { raw in
            let bytes = raw.bindMemory(to: UInt8.self)
            let hasAlpha = (bytes[2] & 0x80) != 0
            let isLandscape = (bytes[4] & 0x80) != 0
            let rawDim = Int(bytes[3] & 7)
            let lLimit = hasAlpha ? 5 : 7
            let lx = max(3, isLandscape ? lLimit : rawDim)
            let ly = max(3, isLandscape ? rawDim : lLimit)
            return (lx, ly, rawDim, lLimit, hasAlpha)
        }

        guard headerInfo.rawAspectDim > 0, headerInfo.rawAspectDim <= headerInfo.lLimit else {
            throw .invalidAspectRatio
        }

        let headerBytes = headerInfo.hasAlpha ? 6 : 5
        let acNibbleCount = triangularACCount(nx: headerInfo.lx, ny: headerInfo.ly)
            + triangularACCount(nx: 3, ny: 3) * 2
            + (headerInfo.hasAlpha ? triangularACCount(nx: 5, ny: 5) : 0)
        let expectedMinBytes = headerBytes + ((acNibbleCount + 1) >> 1)

        guard count >= expectedMinBytes else {
            throw .invalidHashData(expectedMinimumBytes: expectedMinBytes, actualBytes: count)
        }
    }

    // MARK: - Encode (RGBA8 -> ThumbHash Data)

    static func encode(width w: Int, height h: Int, rgba: Data) throws(ThumbHashError) -> Data {
        guard w > 0, h > 0, w <= 100, h <= 100 else {
            throw .invalidDimensions(width: w, height: h)
        }
        let pixelCount = w * h
        let expectedBytes = pixelCount * 4
        guard rgba.count == expectedBytes else {
            throw .invalidPixelBufferCount(expected: expectedBytes, actual: rgba.count)
        }

        // 1. Alpha-weighted average color
        var avgR: Float32 = 0
        var avgG: Float32 = 0
        var avgB: Float32 = 0
        var avgA: Float32 = 0

        rgba.withUnsafeBytes { raw in
            guard let ptr = raw.bindMemory(to: UInt8.self).baseAddress else { return }
            var offset = 0
            let inv255: Float32 = 1.0 / 255.0
            for _ in 0..<pixelCount {
                let alpha = Float32(ptr[offset + 3]) * inv255
                let alphaScale = alpha * inv255
                avgR += alphaScale * Float32(ptr[offset + 0])
                avgG += alphaScale * Float32(ptr[offset + 1])
                avgB += alphaScale * Float32(ptr[offset + 2])
                avgA += alpha
                offset += 4
            }
        }

        if avgA > 0 {
            avgR /= avgA
            avgG /= avgA
            avgB /= avgA
        }

        let hasAlpha = avgA < Float32(pixelCount)
        let lLimit = hasAlpha ? 5 : 7
        let maxWH = Float32(max(w, h))
        let lx = max(1, Int((Float32(lLimit * w) / maxWH).rounded(.toNearestOrAwayFromZero)))
        let ly = max(1, Int((Float32(lLimit * h) / maxWH).rounded(.toNearestOrAwayFromZero)))
        let lNX = max(3, lx)
        let lNY = max(3, ly)

        // 2. Convert RGBA -> planar LPQA (planar layout improves cache locality & vectorization in DCT)
        return withUnsafeTemporaryAllocation(of: Float32.self, capacity: pixelCount * 4) { lpqaBuf in
            let lPlane = lpqaBuf.baseAddress!
            let pPlane = lPlane.advanced(by: pixelCount)
            let qPlane = pPlane.advanced(by: pixelCount)
            let aPlane = qPlane.advanced(by: pixelCount)

            rgba.withUnsafeBytes { raw in
                guard let ptr = raw.bindMemory(to: UInt8.self).baseAddress else { return }
                let inv255: Float32 = 1.0 / 255.0
                var offset = 0
                for i in 0..<pixelCount {
                    let alpha = Float32(ptr[offset + 3]) * inv255
                    let oneMinusAlpha: Float32 = 1.0 - alpha
                    let alphaScale = alpha * inv255
                    let r = avgR * oneMinusAlpha + alphaScale * Float32(ptr[offset + 0])
                    let g = avgG * oneMinusAlpha + alphaScale * Float32(ptr[offset + 1])
                    let b = avgB * oneMinusAlpha + alphaScale * Float32(ptr[offset + 2])
                    lPlane[i] = (r + g + b) / 3.0
                    pPlane[i] = (r + g) * 0.5 - b
                    qPlane[i] = r - g
                    aPlane[i] = alpha
                    offset += 4
                }
            }

            // 3. Precompute 1D cosine tables once across all 4 channels
            let maxNX = max(lNX, hasAlpha ? 5 : 3)
            let maxNY = max(lNY, hasAlpha ? 5 : 3)

            return withUnsafeTemporaryAllocation(of: Float32.self, capacity: w * maxNX) { fxTable in
                withUnsafeTemporaryAllocation(of: Float32.self, capacity: h * maxNY) { fyTable in
                    let fw = Float32(w)
                    let fh = Float32(h)
                    let piOverW = Float32.pi / fw
                    let piOverH = Float32.pi / fh

                    for cx in 0..<maxNX {
                        let fcx = Float32(cx)
                        let rowBase = cx * w
                        for x in 0..<w {
                            fxTable[rowBase + x] = cosF(piOverW * fcx * (Float32(x) + 0.5))
                        }
                    }
                    for cy in 0..<maxNY {
                        let fcy = Float32(cy)
                        let rowBase = cy * h
                        for y in 0..<h {
                            fyTable[rowBase + y] = cosF(piOverH * fcy * (Float32(y) + 0.5))
                        }
                    }

                    let fxBase = fxTable.baseAddress!
                    let fyBase = fyTable.baseAddress!

                    let (lDC, lAC, lScale) = encodePlanarChannel(
                        lPlane, w: w, h: h, nx: lNX, ny: lNY, fxTable: fxBase, fyTable: fyBase
                    )
                    let (pDC, pAC, pScale) = encodePlanarChannel(
                        pPlane, w: w, h: h, nx: 3, ny: 3, fxTable: fxBase, fyTable: fyBase
                    )
                    let (qDC, qAC, qScale) = encodePlanarChannel(
                        qPlane, w: w, h: h, nx: 3, ny: 3, fxTable: fxBase, fyTable: fyBase
                    )
                    let (aDC, aAC, aScale): (Float32, [Float32], Float32) = hasAlpha
                        ? encodePlanarChannel(aPlane, w: w, h: h, nx: 5, ny: 5, fxTable: fxBase, fyTable: fyBase)
                        : (1.0, [], 1.0)

                    // 4. Pack headers & 4-bit AC nibbles (bit-exact with evanw/thumbhash, safely clamped)
                    let isLandscape = w > h
                    let ilDC = quantizeUInt32(63.0 * lDC, max: 63)
                    let ipDC = quantizeUInt32(31.5 + 31.5 * pDC, max: 63)
                    let iqDC = quantizeUInt32(31.5 + 31.5 * qDC, max: 63)
                    let ilScale = quantizeUInt32(31.0 * lScale, max: 31)
                    let iHasAlpha: UInt32 = hasAlpha ? 1 : 0
                    let header24 = ilDC | (ipDC << 6) | (iqDC << 12) | (ilScale << 18) | (iHasAlpha << 23)

                    let ilxy = UInt16(min(max(isLandscape ? ly : lx, 1), 7))
                    let ipScale = UInt16(quantizeUInt32(63.0 * pScale, max: 63))
                    let iqScale = UInt16(quantizeUInt32(63.0 * qScale, max: 63))
                    let iIsLandscape: UInt16 = isLandscape ? 1 : 0
                    let header16 = ilxy | (ipScale << 3) | (iqScale << 9) | (iIsLandscape << 15)

                    var hash = Data(capacity: 28)
                    hash.append(UInt8(header24 & 0xFF))
                    hash.append(UInt8((header24 >> 8) & 0xFF))
                    hash.append(UInt8(header24 >> 16))
                    hash.append(UInt8(header16 & 0xFF))
                    hash.append(UInt8(header16 >> 8))

                    if hasAlpha {
                        let iaDC = UInt8(quantizeUInt32(15.0 * aDC, max: 15))
                        let iaScale = UInt8(quantizeUInt32(15.0 * aScale, max: 15))
                        hash.append(iaDC | (iaScale << 4))
                    }

                    var isOdd = false
                    func writeNibbles(_ values: [Float32]) {
                        for value in values {
                            let nibble = UInt8(quantizeUInt32(15.0 * value, max: 15))
                            if isOdd {
                                hash[hash.count - 1] |= nibble << 4
                            } else {
                                hash.append(nibble)
                            }
                            isOdd.toggle()
                        }
                    }

                    writeNibbles(lAC)
                    writeNibbles(pAC)
                    writeNibbles(qAC)
                    if hasAlpha {
                        writeNibbles(aAC)
                    }

                    return hash
                }
            }
        }
    }

    // MARK: - Decode (ThumbHash Data -> RGBA8 Image)

    static func decode(hash: Data) -> ThumbHashRGBAImage {
        hash.withUnsafeBytes { raw in
            let bytes = raw.bindMemory(to: UInt8.self).baseAddress!

            let h0 = UInt32(bytes[0])
            let h1 = UInt32(bytes[1])
            let h2 = UInt32(bytes[2])
            let h3 = UInt16(bytes[3])
            let h4 = UInt16(bytes[4])
            let header24 = h0 | (h1 << 8) | (h2 << 16)
            let header16 = h3 | (h4 << 8)

            let lDC = Float32(header24 & 63) / 63.0
            let pDC = Float32((header24 >> 6) & 63) / 31.5 - 1.0
            let qDC = Float32((header24 >> 12) & 63) / 31.5 - 1.0
            let lScale = Float32((header24 >> 18) & 31) / 31.0
            let hasAlpha = (header24 >> 23) != 0

            let pScale = Float32((header16 >> 3) & 63) / 63.0
            let qScale = Float32((header16 >> 9) & 63) / 63.0
            let isLandscape = (header16 >> 15) != 0

            let dimBits = Int(header16 & 7)
            let lLimit = hasAlpha ? 5 : 7
            let lx = max(3, isLandscape ? lLimit : dimBits)
            let ly = max(3, isLandscape ? dimBits : lLimit)

            var aDC: Float32 = 1.0
            var aScale: Float32 = 1.0
            if hasAlpha {
                aDC = Float32(bytes[5] & 15) / 15.0
                aScale = Float32(bytes[5] >> 4) / 15.0
            }

            // Decode AC coefficients into stack-allocated buffers (max 28 + 5 + 5 + 14 = 52 floats)
            let acStart = hasAlpha ? 6 : 5
            var acIndex = 0
            let lCount = triangularACCount(nx: lx, ny: ly)
            let pqCount = 5 // triangularACCount(3, 3)
            let aCount = hasAlpha ? 14 : 0 // triangularACCount(5, 5)
            let totalAC = lCount + pqCount * 2 + aCount

            return withUnsafeTemporaryAllocation(of: Float32.self, capacity: max(totalAC, 1)) { acBuf in
                let lAC = acBuf.baseAddress!
                let pAC = lAC.advanced(by: lCount)
                let qAC = pAC.advanced(by: pqCount)
                let aAC = qAC.advanced(by: pqCount)

                func readChannel(into dst: UnsafeMutablePointer<Float32>, count: Int, scale: Float32) {
                    for i in 0..<count {
                        let byteVal = bytes[acStart + (acIndex >> 1)]
                        let shift = (acIndex & 1) << 2
                        let nibble = Float32((byteVal >> shift) & 15)
                        dst[i] = (nibble / 7.5 - 1.0) * scale
                        acIndex += 1
                    }
                }

                readChannel(into: lAC, count: lCount, scale: lScale)
                // Boost chroma saturation by 1.25x to compensate for quantization (official spec)
                readChannel(into: pAC, count: pqCount, scale: pScale * 1.25)
                readChannel(into: qAC, count: pqCount, scale: qScale * 1.25)
                if hasAlpha {
                    readChannel(into: aAC, count: aCount, scale: aScale)
                }

                let ratio = Float32(isLandscape ? lLimit : dimBits) / Float32(isLandscape ? dimBits : lLimit)
                let w = max(1, Int((ratio > 1 ? 32.0 : 32.0 * ratio).rounded(.toNearestOrAwayFromZero)))
                let h = max(1, Int((ratio > 1 ? 32.0 / ratio : 32.0).rounded(.toNearestOrAwayFromZero)))

                let cxStop = max(lx, hasAlpha ? 5 : 3)
                let cyStop = max(ly, hasAlpha ? 5 : 3)

                var rgba = Data(count: w * h * 4)

                // Precompute fx[x * cxStop + cx] and fy2[y * cyStop + cy] ONCE (~32x fewer cos calls!)
                withUnsafeTemporaryAllocation(of: Float32.self, capacity: w * cxStop) { fxTable in
                    withUnsafeTemporaryAllocation(of: Float32.self, capacity: h * cyStop) { fy2Table in
                        let piOverW = Float32.pi / Float32(w)
                        let piOverH = Float32.pi / Float32(h)

                        for x in 0..<w {
                            let xAngle = piOverW * (Float32(x) + 0.5)
                            let row = x * cxStop
                            for cx in 0..<cxStop {
                                fxTable[row + cx] = cosF(xAngle * Float32(cx))
                            }
                        }
                        for y in 0..<h {
                            let yAngle = piOverH * (Float32(y) + 0.5)
                            let row = y * cyStop
                            for cy in 0..<cyStop {
                                fy2Table[row + cy] = cosF(yAngle * Float32(cy)) * 2.0
                            }
                        }

                        let fxBase = fxTable.baseAddress!
                        let fy2Base = fy2Table.baseAddress!

                        rgba.withUnsafeMutableBytes { outRaw in
                            var outPtr = outRaw.bindMemory(to: UInt8.self).baseAddress!

                            for y in 0..<h {
                                let fy2 = fy2Base.advanced(by: y * cyStop)

                                for x in 0..<w {
                                    let fx = fxBase.advanced(by: x * cxStop)

                                    var l = lDC
                                    var p = pDC
                                    var q = qDC
                                    var a = aDC

                                    // Decode L
                                    var j = 0
                                    for cy in 0..<ly {
                                        var cx = (cy > 0) ? 0 : 1
                                        let fy2Val = fy2[cy]
                                        let limit = lx * (ly - cy)
                                        while cx * ly < limit {
                                            l += lAC[j] * fx[cx] * fy2Val
                                            j += 1
                                            cx += 1
                                        }
                                    }

                                    // Decode P & Q (fixed 3x3 triangular grid: 5 terms, unrolled for speed)
                                    let f10 = fx[1] * fy2[0]
                                    let f20 = fx[2] * fy2[0]
                                    let f01 = fx[0] * fy2[1]
                                    let f11 = fx[1] * fy2[1]
                                    let f02 = fx[0] * fy2[2]

                                    p += pAC[0] * f10 + pAC[1] * f20 + pAC[2] * f01 + pAC[3] * f11 + pAC[4] * f02
                                    q += qAC[0] * f10 + qAC[1] * f20 + qAC[2] * f01 + qAC[3] * f11 + qAC[4] * f02

                                    // Decode A (fixed 5x5 triangular grid: 14 terms)
                                    if hasAlpha {
                                        j = 0
                                        for cy in 0..<5 {
                                            var cx = (cy > 0) ? 0 : 1
                                            let fy2Val = fy2[cy]
                                            let cxEnd = 5 - cy
                                            while cx < cxEnd {
                                                a += aAC[j] * fx[cx] * fy2Val
                                                j += 1
                                                cx += 1
                                            }
                                        }
                                    }

                                    // Convert LPQA -> straight RGBA8 (bit-exact with evanw/thumbhash)
                                    var b = l - (2.0 / 3.0) * p
                                    var r = (3.0 * l - b + q) * 0.5
                                    var g = r - q

                                    r = max(0, 255.0 * min(1.0, r))
                                    g = max(0, 255.0 * min(1.0, g))
                                    b = max(0, 255.0 * min(1.0, b))
                                    a = max(0, 255.0 * min(1.0, a))

                                    outPtr[0] = UInt8(r)
                                    outPtr[1] = UInt8(g)
                                    outPtr[2] = UInt8(b)
                                    outPtr[3] = UInt8(a)
                                    outPtr = outPtr.advanced(by: 4)
                                }
                            }
                        }
                    }
                }

                return ThumbHashRGBAImage(validatedWidth: w, height: h, rgba: rgba)
            }
        }
    }

    // MARK: - Header Queries

    static func averageColor(hash: Data) -> ThumbHashColor {
        hash.withUnsafeBytes { raw in
            let bytes = raw.bindMemory(to: UInt8.self).baseAddress!
            let header = UInt32(bytes[0]) | (UInt32(bytes[1]) << 8) | (UInt32(bytes[2]) << 16)
            let l = Float32(header & 63) / 63.0
            let p = Float32((header >> 6) & 63) / 31.5 - 1.0
            let q = Float32((header >> 12) & 63) / 31.5 - 1.0
            let hasAlpha = (header >> 23) != 0
            let a: Float32 = hasAlpha ? (Float32(bytes[5] & 15) / 15.0) : 1.0

            let b = l - (2.0 / 3.0) * p
            let r = (3.0 * l - b + q) * 0.5
            let g = r - q

            return ThumbHashColor(
                red: max(0, min(1, r)),
                green: max(0, min(1, g)),
                blue: max(0, min(1, b)),
                alpha: a
            )
        }
    }

    static func approximateAspectRatio(hash: Data) -> Float32 {
        hash.withUnsafeBytes { raw in
            let bytes = raw.bindMemory(to: UInt8.self).baseAddress!
            let header = bytes[3]
            let hasAlpha = (bytes[2] & 0x80) != 0
            let isLandscape = (bytes[4] & 0x80) != 0
            let lLimit = hasAlpha ? 5 : 7
            let lx = isLandscape ? lLimit : Int(header & 7)
            let ly = isLandscape ? Int(header & 7) : lLimit
            return Float32(lx) / Float32(ly)
        }
    }

    // MARK: - Helpers

    @inline(__always)
    private static func cosF(_ x: Float32) -> Float32 {
        #if canImport(Darwin)
        Darwin.cosf(x)
        #elseif canImport(Glibc)
        Glibc.cosf(x)
        #elseif canImport(Musl)
        Musl.cosf(x)
        #elseif canImport(ucrt)
        ucrt.cosf(x)
        #else
        Foundation.cos(x)
        #endif
    }

    @inline(__always)
    private static func quantizeUInt32(_ value: Float32, max upperBound: UInt32) -> UInt32 {
        let rounded = value.rounded(.toNearestOrAwayFromZero)
        guard rounded.isFinite, rounded > 0 else { return 0 }
        let clamped = min(rounded, Float32(upperBound))
        return UInt32(clamped)
    }

    @inline(__always)
    private static func triangularACCount(nx: Int, ny: Int) -> Int {
        var count = 0
        for cy in 0..<ny {
            var cx = (cy > 0) ? 0 : 1
            let limit = nx * (ny - cy)
            while cx * ny < limit {
                count += 1
                cx += 1
            }
        }
        return count
    }

    /// Separable 2D DCT encoding on a contiguous planar Float32 channel.
    private static func encodePlanarChannel(
        _ channel: UnsafePointer<Float32>,
        w: Int,
        h: Int,
        nx: Int,
        ny: Int,
        fxTable: UnsafePointer<Float32>,
        fyTable: UnsafePointer<Float32>
    ) -> (dc: Float32, ac: [Float32], scale: Float32) {
        var dc: Float32 = 0
        var ac: [Float32] = []
        ac.reserveCapacity(triangularACCount(nx: nx, ny: ny))
        var scale: Float32 = 0
        let invWH: Float32 = 1.0 / Float32(w * h)

        for cy in 0..<ny {
            let fy = fyTable.advanced(by: cy * h)
            var cx = 0
            let limit = nx * (ny - cy)
            while cx * ny < limit {
                let fx = fxTable.advanced(by: cx * w)
                var sum: Float32 = 0

                for y in 0..<h {
                    let rowPtr = channel.advanced(by: y * w)
                    var rowSum: Float32 = 0
                    var x = 0
                    // 4-wide SIMD dot product over the contiguous row
                    let simdEnd = w & ~3
                    var acc = SIMD4<Float32>.zero
                    while x < simdEnd {
                        let v = SIMD4<Float32>(
                            rowPtr[x],
                            rowPtr[x + 1],
                            rowPtr[x + 2],
                            rowPtr[x + 3]
                        )
                        let c = SIMD4<Float32>(
                            fx[x],
                            fx[x + 1],
                            fx[x + 2],
                            fx[x + 3]
                        )
                        acc += v * c
                        x += 4
                    }
                    rowSum = acc.sum()
                    while x < w {
                        rowSum += rowPtr[x] * fx[x]
                        x += 1
                    }
                    sum += rowSum * fy[y]
                }

                let coeff = sum * invWH
                if cx > 0 || cy > 0 {
                    ac.append(coeff)
                    scale = max(scale, abs(coeff))
                } else {
                    dc = coeff
                }
                cx += 1
            }
        }

        if scale > 0 {
            let invScale: Float32 = 0.5 / scale
            for i in 0..<ac.count {
                ac[i] = 0.5 + invScale * ac[i]
            }
        }

        return (dc, ac, scale)
    }
}
