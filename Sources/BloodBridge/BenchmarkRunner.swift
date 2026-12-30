import Foundation

public enum BenchmarkKind: String, CaseIterable, Identifiable, Sendable {
    case primeSieve = "Prime Sieve (2M)"
    case matmul = "Matrix Multiply (256×256)"
    case mandelbrot = "Mandelbrot (640×480)"
    case fnvHash = "FNV-1a Hash (32 MB Slice)"
    case ffiCall = "FFI Call Overhead (5M Calls)"

    public var id: String { rawValue }

    public var slug: String {
        switch self {
        case .primeSieve: return "prime_sieve_2m"
        case .matmul: return "matmul_256"
        case .mandelbrot: return "mandelbrot_640x480"
        case .fnvHash: return "fnv1a_32mb"
        case .ffiCall: return "ffi_call_5m"
        }
    }

    public var shortTitle: String {
        switch self {
        case .primeSieve: return "Prime Sieve"
        case .matmul: return "Matrix Multiply"
        case .mandelbrot: return "Mandelbrot Grid"
        case .fnvHash: return "FNV-1a Slice Hash"
        case .ffiCall: return "FFI Call Overhead"
        }
    }

    public var shortDetail: String {
        switch self {
        case .primeSieve: return "Up to 2,000,000 · byte array mutation"
        case .matmul: return "256×256 f64 (i-k-j) · dense FP loops"
        case .mandelbrot: return "640×480 · 128 max iterations"
        case .fnvHash: return "32 MB zero-copy Swift [UInt8] → Blood [u8]"
        case .ffiCall: return "5M blood_add calls vs @inline(never) Swift"
        }
    }

    public var subtitle: String {
        switch self {
        case .primeSieve:
            return "Sieve of Eratosthenes up to 2,000,000 — tight byte array mutation"
        case .matmul:
            return "Dense 256×256 Double matrix multiply (i-k-j) — FP throughput"
        case .mandelbrot:
            return "640×480 escape grid, 128 max iterations — FP arithmetic & branching"
        case .fnvHash:
            return "Zero-copy 32 MB Swift [UInt8] → Blood [u8] C-ABI slice hash"
        case .ffiCall:
            return "5,000,000 direct C-ABI calls (`blood_add`) vs `@inline(never)` Swift"
        }
    }
}

public struct BenchmarkResult: Identifiable, Sendable {
    public let id: String
    public let kind: BenchmarkKind
    public let runs: Int
    public let bloodSamplesMs: [Double]
    public let swiftSamplesMs: [Double]
    public let bloodMedianMs: Double
    public let bloodMinMs: Double
    public let bloodMaxMs: Double
    public let swiftMedianMs: Double
    public let swiftMinMs: Double
    public let swiftMaxMs: Double
    public let bloodChecksum: String
    public let swiftChecksum: String
    public let parityMatched: Bool

    /// > 1.0 means Blood was faster; < 1.0 means Swift was faster.
    public var bloodSpeedup: Double {
        guard bloodMedianMs > 0 else { return 1.0 }
        return swiftMedianMs / bloodMedianMs
    }
}

public enum BenchmarkRunner {
    private static func measurePairMs(
        runs: Int,
        blood: () -> Void,
        swift: () -> Void
    ) -> (
        blood: (samples: [Double], median: Double, min: Double, max: Double),
        swift: (samples: [Double], median: Double, min: Double, max: Double)
    ) {
        // Warmup both engines before recording trials
        blood()
        swift()
        let clock = ContinuousClock()
        var bloodRaw: [Double] = []
        var swiftRaw: [Double] = []
        bloodRaw.reserveCapacity(runs)
        swiftRaw.reserveCapacity(runs)

        // Interleave order (AB / BA) across trials to balance transient scheduling/thermal jitter
        for trial in 0..<runs {
            if trial.isMultiple(of: 2) {
                let bElapsed = clock.measure { blood() }
                let sElapsed = clock.measure { swift() }
                bloodRaw.append(Double(bElapsed.components.seconds) * 1_000.0 + Double(bElapsed.components.attoseconds) / 1e15)
                swiftRaw.append(Double(sElapsed.components.seconds) * 1_000.0 + Double(sElapsed.components.attoseconds) / 1e15)
            } else {
                let sElapsed = clock.measure { swift() }
                let bElapsed = clock.measure { blood() }
                swiftRaw.append(Double(sElapsed.components.seconds) * 1_000.0 + Double(sElapsed.components.attoseconds) / 1e15)
                bloodRaw.append(Double(bElapsed.components.seconds) * 1_000.0 + Double(bElapsed.components.attoseconds) / 1e15)
            }
        }

        func summarize(_ samples: [Double]) -> (samples: [Double], median: Double, min: Double, max: Double) {
            let sorted = samples.sorted()
            let median = sorted[sorted.count / 2]
            return (samples, median, sorted.first ?? median, sorted.last ?? median)
        }

        return (summarize(bloodRaw), summarize(swiftRaw))
    }

    public static func run(kind: BenchmarkKind, runs: Int = 9) -> BenchmarkResult {
        BloodEngine.withBloodThread {
            switch kind {
            case .primeSieve:
                let limit: UInt64 = 2_000_000
                var bRes: UInt64 = 0
                var sRes: UInt64 = 0
                let times = measurePairMs(
                    runs: runs,
                    blood: { bRes = BloodEngine.countPrimes(limit: limit) },
                    swift: { sRes = SwiftReferenceEngine.countPrimes(limit: limit) }
                )
                return BenchmarkResult(
                    id: kind.id,
                    kind: kind,
                    runs: runs,
                    bloodSamplesMs: times.blood.samples,
                    swiftSamplesMs: times.swift.samples,
                    bloodMedianMs: times.blood.median,
                    bloodMinMs: times.blood.min,
                    bloodMaxMs: times.blood.max,
                    swiftMedianMs: times.swift.median,
                    swiftMinMs: times.swift.min,
                    swiftMaxMs: times.swift.max,
                    bloodChecksum: "\(bRes) primes",
                    swiftChecksum: "\(sRes) primes",
                    parityMatched: bRes == sRes
                )

            case .matmul:
                let n: UInt64 = 256
                var bRes: Double = 0
                var sRes: Double = 0
                let times = measurePairMs(
                    runs: runs,
                    blood: { bRes = BloodEngine.matmulChecksum(n: n) },
                    swift: { sRes = SwiftReferenceEngine.matmulChecksum(n: n) }
                )
                let matched = abs(bRes - sRes) < 1e-6
                return BenchmarkResult(
                    id: kind.id,
                    kind: kind,
                    runs: runs,
                    bloodSamplesMs: times.blood.samples,
                    swiftSamplesMs: times.swift.samples,
                    bloodMedianMs: times.blood.median,
                    bloodMinMs: times.blood.min,
                    bloodMaxMs: times.blood.max,
                    swiftMedianMs: times.swift.median,
                    swiftMinMs: times.swift.min,
                    swiftMaxMs: times.swift.max,
                    bloodChecksum: String(format: "%.6f", bRes),
                    swiftChecksum: String(format: "%.6f", sRes),
                    parityMatched: matched
                )

            case .mandelbrot:
                let w: UInt32 = 640
                let h: UInt32 = 480
                let maxIter: UInt32 = 128
                var bRes: UInt64 = 0
                var sRes: UInt64 = 0
                let times = measurePairMs(
                    runs: runs,
                    blood: { bRes = BloodEngine.mandelbrotCount(width: w, height: h, maxIter: maxIter) },
                    swift: { sRes = SwiftReferenceEngine.mandelbrotCount(width: w, height: h, maxIter: maxIter) }
                )
                return BenchmarkResult(
                    id: kind.id,
                    kind: kind,
                    runs: runs,
                    bloodSamplesMs: times.blood.samples,
                    swiftSamplesMs: times.swift.samples,
                    bloodMedianMs: times.blood.median,
                    bloodMinMs: times.blood.min,
                    bloodMaxMs: times.blood.max,
                    swiftMedianMs: times.swift.median,
                    swiftMinMs: times.swift.min,
                    swiftMaxMs: times.swift.max,
                    bloodChecksum: "\(bRes) iters",
                    swiftChecksum: "\(sRes) iters",
                    parityMatched: bRes == sRes
                )

            case .fnvHash:
                let count = 32 * 1024 * 1024
                var payload = [UInt8](repeating: 0, count: count)
                for i in 0..<count {
                    payload[i] = UInt8(truncatingIfNeeded: i &* 31 &+ 17)
                }
                var bRes: UInt64 = 0
                var sRes: UInt64 = 0
                let times = measurePairMs(
                    runs: runs,
                    blood: { bRes = BloodEngine.hashBytes(payload) },
                    swift: { sRes = SwiftReferenceEngine.hashBytes(payload) }
                )
                return BenchmarkResult(
                    id: kind.id,
                    kind: kind,
                    runs: runs,
                    bloodSamplesMs: times.blood.samples,
                    swiftSamplesMs: times.swift.samples,
                    bloodMedianMs: times.blood.median,
                    bloodMinMs: times.blood.min,
                    bloodMaxMs: times.blood.max,
                    swiftMedianMs: times.swift.median,
                    swiftMinMs: times.swift.min,
                    swiftMaxMs: times.swift.max,
                    bloodChecksum: String(format: "0x%016llx", bRes),
                    swiftChecksum: String(format: "0x%016llx", sRes),
                    parityMatched: bRes == sRes
                )

            case .ffiCall:
                let iters = 5_000_000
                var bAcc: Int64 = 0
                var sAcc: Int64 = 0
                let times = measurePairMs(
                    runs: runs,
                    blood: {
                        var acc: Int64 = 0
                        for i in 0..<iters {
                            acc = BloodEngine.add(acc, Int64(i & 7))
                        }
                        bAcc = acc
                    },
                    swift: {
                        var acc: Int64 = 0
                        for i in 0..<iters {
                            acc = SwiftReferenceEngine.add(acc, Int64(i & 7))
                        }
                        sAcc = acc
                    }
                )
                return BenchmarkResult(
                    id: kind.id,
                    kind: kind,
                    runs: runs,
                    bloodSamplesMs: times.blood.samples,
                    swiftSamplesMs: times.swift.samples,
                    bloodMedianMs: times.blood.median,
                    bloodMinMs: times.blood.min,
                    bloodMaxMs: times.blood.max,
                    swiftMedianMs: times.swift.median,
                    swiftMinMs: times.swift.min,
                    swiftMaxMs: times.swift.max,
                    bloodChecksum: "\(bAcc)",
                    swiftChecksum: "\(sAcc)",
                    parityMatched: bAcc == sAcc
                )
            }
        }
    }

    public static func formatCSV(results: [BenchmarkResult]) -> String {
        var lines: [String] = [
            "workload,trial,blood_ms,swift_ms,parity_matched,checksum"
        ]
        for r in results {
            let count = min(r.bloodSamplesMs.count, r.swiftSamplesMs.count)
            for idx in 0..<count {
                lines.append(
                    String(
                        format: "%@,%d,%.4f,%.4f,%@,\"%@\"",
                        r.kind.slug,
                        idx + 1,
                        r.bloodSamplesMs[idx],
                        r.swiftSamplesMs[idx],
                        r.parityMatched ? "true" : "false",
                        r.bloodChecksum
                    )
                )
            }
        }
        return lines.joined(separator: "\n") + "\n"
    }
}
