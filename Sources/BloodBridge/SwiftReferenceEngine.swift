import Foundation

/// Pure-Swift reference implementations using the exact same algorithms as `blood_core/lib.blood`
/// for fair, apples-to-apples Release (`-O`) benchmarking.
public enum SwiftReferenceEngine {
    @inline(never)
    public static func add(_ a: Int64, _ b: Int64) -> Int64 {
        a &+ b
    }

    public static func countPrimes(limit: UInt64) -> UInt64 {
        if limit < 2 { return 0 }
        let size = Int(limit) + 1
        var isPrime = [UInt8](repeating: 1, count: size)
        isPrime[0] = 0
        isPrime[1] = 0

        var p = 2
        let limitInt = Int(limit)
        while p * p <= limitInt {
            if isPrime[p] == 1 {
                var m = p * p
                while m <= limitInt {
                    isPrime[m] = 0
                    m += p
                }
            }
            p += 1
        }

        var count: UInt64 = 0
        var i = 2
        while i <= limitInt {
            if isPrime[i] == 1 {
                count += 1
            }
            i += 1
        }
        return count
    }

    public static func matmulChecksum(n: UInt64) -> Double {
        if n == 0 { return 0.0 }
        let nInt = Int(n)
        let total = nInt * nInt
        var a = [Double](repeating: 0.0, count: total)
        var b = [Double](repeating: 0.0, count: total)
        var c = [Double](repeating: 0.0, count: total)

        let invN = 1.0 / Double(nInt)
        for i in 0..<nInt {
            let row = i * nInt
            for j in 0..<nInt {
                let idx = row + j
                a[idx] = Double((i * 3 + j * 7 + 1) % 97) * invN
                b[idx] = Double((i * 5 + j * 11 + 3) % 89) * invN
            }
        }

        for r in 0..<nInt {
            let rOff = r * nInt
            for k in 0..<nInt {
                let aik = a[rOff + k]
                let kOff = k * nInt
                for col in 0..<nInt {
                    c[rOff + col] += aik * b[kOff + col]
                }
            }
        }

        var sum = 0.0
        for idx in 0..<total {
            sum += c[idx]
        }
        return sum
    }

    public static func mandelbrotCount(width: UInt32, height: UInt32, maxIter: UInt32) -> UInt64 {
        if width == 0 || height == 0 || maxIter == 0 { return 0 }
        let wF = Double(width)
        let hF = Double(height)
        var totalIters: UInt64 = 0

        for py in 0..<height {
            let cy = (Double(py) / hF) * 2.4 - 1.2
            for px in 0..<width {
                let cx = (Double(px) / wF) * 3.2 - 2.2
                var zx = 0.0
                var zy = 0.0
                var iter: UInt32 = 0
                while iter < maxIter {
                    let zx2 = zx * zx
                    let zy2 = zy * zy
                    if zx2 + zy2 > 4.0 {
                        break
                    }
                    zy = 2.0 * zx * zy + cy
                    zx = zx2 - zy2 + cx
                    iter += 1
                }
                totalIters += UInt64(iter)
            }
        }
        return totalIters
    }

    @discardableResult
    public static func renderMandelbrot(
        width: Int,
        height: Int,
        maxIter: UInt32,
        centerX: Double,
        centerY: Double,
        scale: Double,
        into rgba: inout [UInt8]
    ) -> UInt64 {
        let needed = width * height * 4
        if rgba.count < needed {
            rgba = [UInt8](repeating: 0, count: needed)
        }
        if width == 0 || height == 0 || maxIter == 0 { return 0 }

        let wF = Double(width)
        let hF = Double(height)
        let aspect = wF / hF
        let invMax = 1.0 / Double(maxIter)
        var totalIters: UInt64 = 0

        for py in 0..<height {
            let ny = (Double(py) / hF - 0.5) * scale
            let cy = centerY + ny
            for px in 0..<width {
                let nx = (Double(px) / wF - 0.5) * scale * aspect
                let cx = centerX + nx
                var zx = 0.0
                var zy = 0.0
                var iter: UInt32 = 0
                while iter < maxIter {
                    let zx2 = zx * zx
                    let zy2 = zy * zy
                    if zx2 + zy2 > 4.0 {
                        break
                    }
                    zy = 2.0 * zx * zy + cy
                    zx = zx2 - zy2 + cx
                    iter += 1
                }
                totalIters += UInt64(iter)
                let off = (py * width + px) * 4
                if iter == maxIter {
                    rgba[off] = 10
                    rgba[off + 1] = 12
                    rgba[off + 2] = 20
                    rgba[off + 3] = 255
                } else {
                    let t = Double(iter) * invMax
                    let rF = (9.0 * (1.0 - t) * t * t * t * 255.0) + (t * 210.0)
                    let gF = 15.0 * (1.0 - t) * (1.0 - t) * t * t * 255.0
                    let bF = 8.5 * (1.0 - t) * (1.0 - t) * (1.0 - t) * t * 255.0 + 28.0
                    rgba[off] = rF > 255.0 ? 255 : UInt8(rF)
                    rgba[off + 1] = gF > 255.0 ? 255 : UInt8(gF)
                    rgba[off + 2] = bF > 255.0 ? 255 : UInt8(bF)
                    rgba[off + 3] = 255
                }
            }
        }
        return totalIters
    }

    public static func hashBytes(_ bytes: [UInt8]) -> UInt64 {
        var hash: UInt64 = 14695981039346656037
        let prime: UInt64 = 1099511628211
        for byte in bytes {
            hash ^= UInt64(byte)
            hash = hash &* prime
        }
        return hash
    }
}
